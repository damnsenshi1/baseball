-- Topluluk akışı: gönderi, etkinlik ve anket tek yerde.
create table public.community_items(
  id uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('post','event','poll')),
  body text not null default '' check (char_length(body) <= 2000),
  media_urls text[] not null default '{}' check (cardinality(media_urls) <= 6),
  media_ratio real check (media_ratio between 0.2 and 5),
  options text[] not null default '{}',
  starts_at timestamptz,
  place text check (char_length(place) <= 120),
  capacity int check (capacity between 2 and 1000),
  pinned_at timestamptz,
  closed boolean not null default false,
  reminded boolean not null default false,
  created_at timestamptz not null default now(),
  check (kind <> 'post' or body <> '' or cardinality(media_urls) > 0),
  check (kind <> 'event' or (body <> '' and starts_at is not null)),
  check (kind <> 'poll' or (body <> '' and cardinality(options) between 2 and 6))
);
create index community_items_feed on public.community_items(community_id, created_at desc);
create index community_items_events on public.community_items(starts_at) where kind = 'event';

-- Gönderide 1: beğeni. Etkinlikte 1: geliyorum, 0: gelemiyorum. Ankette seçenek sırası.
create table public.community_item_votes(
  item_id uuid not null references public.community_items(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  choice smallint not null check (choice between 0 and 5),
  created_at timestamptz not null default now(),
  primary key (item_id, user_id)
);
create table public.community_item_comments(
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.community_items(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 600),
  created_at timestamptz not null default now()
);
create index community_item_comments_item on public.community_item_comments(item_id, created_at);

-- Kültür: kurucunun eklediği yapımlar ve üye yorumları.
create table public.culture_items(
  key text primary key check (key ~ '^[a-z0-9-]{2,60}$'),
  title text not null check (char_length(title) between 1 and 80),
  type text not null check (char_length(type) between 2 and 40),
  sport text not null check (char_length(sport) between 2 and 40),
  summary text not null check (char_length(summary) between 5 and 200),
  details text not null default '' check (char_length(details) <= 1200),
  hidden boolean not null default false,
  created_at timestamptz not null default now()
);
create table public.culture_reviews(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  item_key text not null check (char_length(item_key) <= 60),
  body text not null check (char_length(body) between 2 and 400),
  created_at timestamptz not null default now(),
  unique (user_id, item_key)
);
create index culture_reviews_item on public.culture_reviews(item_key, created_at desc);

do $$ declare t text; begin
  foreach t in array array['community_items','community_item_votes','community_item_comments','culture_items','culture_reviews'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format('create policy mfa_gate on public.%I as restrictive for all to authenticated using ((select public.mfa_ok())) with check ((select public.mfa_ok()))', t);
  end loop;
end $$;

create or replace function public.can_see_community(p_community uuid) returns boolean language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and (community_is_open(p_community) or is_community_member(p_community) or is_community_manager(p_community))
$$;
create or replace function public._item_community(p_item uuid) returns uuid language sql stable security definer set search_path = public as $$ select community_id from community_items where id = p_item $$;
revoke all on function public.can_see_community(uuid), public._item_community(uuid) from public, anon;
grant execute on function public.can_see_community(uuid), public._item_community(uuid) to authenticated;

grant select, delete on public.community_items to authenticated;
grant insert(community_id, user_id, kind, body, media_urls, media_ratio, options, starts_at, place, capacity) on public.community_items to authenticated;
grant update(body, starts_at, place, capacity, closed) on public.community_items to authenticated;
create policy items_read on public.community_items for select to authenticated using (can_see_community(community_id) and not blocked_between(user_id, auth.uid()));
create policy items_add on public.community_items for insert to authenticated with check (user_id = auth.uid() and (is_community_member(community_id) or is_community_manager(community_id)) and (kind <> 'event' or starts_at > now() - interval '1 hour'));
create policy items_edit on public.community_items for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy items_delete on public.community_items for delete to authenticated using (user_id = auth.uid() or is_community_manager(community_id));

grant select, insert, delete on public.community_item_comments to authenticated;
create policy item_comments_read on public.community_item_comments for select to authenticated using (can_see_community(_item_community(item_id)) and not blocked_between(user_id, auth.uid()));
create policy item_comments_add on public.community_item_comments for insert to authenticated with check (user_id = auth.uid() and (is_community_member(_item_community(item_id)) or is_community_manager(_item_community(item_id))));
create policy item_comments_delete on public.community_item_comments for delete to authenticated using (user_id = auth.uid() or is_community_manager(_item_community(item_id)));

grant select, insert, delete on public.culture_reviews to authenticated;
create policy reviews_read on public.culture_reviews for select to authenticated using (not blocked_between(user_id, auth.uid()));
create policy reviews_add on public.culture_reviews for insert to authenticated with check (user_id = auth.uid());
create policy reviews_delete on public.culture_reviews for delete to authenticated using (user_id = auth.uid());
grant select, insert, update, delete on public.culture_items to authenticated;
create policy culture_read on public.culture_items for select to authenticated using (true);
create policy culture_add on public.culture_items for insert to authenticated with check (is_admin());
create policy culture_edit on public.culture_items for update to authenticated using (is_admin()) with check (is_admin());
create policy culture_delete on public.culture_items for delete to authenticated using (is_admin());

create trigger sanction_guard before insert on public.community_items for each row execute function public.baseball_enforce_write_sanction();
create trigger sanction_guard before insert on public.community_item_comments for each row execute function public.baseball_enforce_write_sanction();
create trigger sanction_guard before insert on public.culture_reviews for each row execute function public.baseball_enforce_write_sanction();

create or replace function public.community_feed(p_community uuid, p_kind text default '', p_before timestamptz default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid();
begin
  if not mfa_ok() or not can_see_community(p_community) then raise exception 'yetki_yok' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(x) - 'sira' order by x.sira, case when p_kind = 'event' then x.starts_at end, x.created_at desc) from (
    select i.id, i.user_id, i.kind, i.body, i.media_urls, i.media_ratio, i.options, i.starts_at, i.place, i.capacity, i.closed, i.created_at, i.pinned_at is not null as pinned,
      case when i.pinned_at is not null and p_kind = '' then 0 else 1 end as sira,
      coalesce(o.display_name, o.username) as author, o.avatar_url as avatar, o.avatar_frame as frame,
      (select v.choice from community_item_votes v where v.item_id = i.id and v.user_id = u) as mine,
      (select count(*) from community_item_comments c where c.item_id = i.id) as comments,
      (select coalesce(jsonb_object_agg(s.choice::text, s.n), '{}') from (select v.choice, count(*) n from community_item_votes v where v.item_id = i.id group by 1) s) as votes,
      case when i.kind = 'event' then (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'name', coalesce(g.display_name, g.username), 'avatar', g.avatar_url)), '[]') from
        (select p.* from community_item_votes v join profiles p on p.id = v.user_id where v.item_id = i.id and v.choice = 1 order by v.created_at limit 5) g) end as going
    from community_items i join profiles o on o.id = i.user_id
    where i.community_id = p_community and not blocked_between(i.user_id, u)
      and (p_kind = '' or i.kind = p_kind) and (p_kind <> 'event' or i.starts_at > now() - interval '3 hours')
      and (p_before is null or (i.created_at < p_before and (p_kind <> '' or i.pinned_at is null)))
    order by sira, case when p_kind = 'event' then i.starts_at end, i.created_at desc limit 20) x), '[]'::jsonb);
end $$;

-- Aynı seçime yeniden basınca geri alınır. Kontenjan dolunca yeni katılım alınmaz.
create or replace function public.community_vote(p_item uuid, p_choice int) returns smallint
language plpgsql security definer set search_path = public as $$
declare i community_items; u uuid := auth.uid(); v smallint;
begin
  select * into i from community_items where id = p_item for update;
  if i.id is null or not mfa_ok() or not (is_community_member(i.community_id) or is_community_manager(i.community_id)) then raise exception 'yetki_yok' using errcode = '42501'; end if;
  if i.closed or (i.kind = 'event' and i.starts_at < now()) then raise exception 'kapali' using errcode = '22023'; end if;
  if p_choice < 0 or p_choice > (case i.kind when 'poll' then cardinality(i.options) - 1 else 1 end) or (i.kind = 'post' and p_choice <> 1) then raise exception 'secim_gecersiz' using errcode = '22023'; end if;
  select choice into v from community_item_votes where item_id = p_item and user_id = u;
  if v = p_choice then delete from community_item_votes where item_id = p_item and user_id = u; return null; end if;
  if i.kind = 'event' and p_choice = 1 and i.capacity is not null and (select count(*) from community_item_votes where item_id = p_item and choice = 1) >= i.capacity then raise exception 'dolu' using errcode = '22023'; end if;
  insert into community_item_votes(item_id, user_id, choice) values(p_item, u, p_choice) on conflict (item_id, user_id) do update set choice = excluded.choice, created_at = now();
  return p_choice;
end $$;
create or replace function public.community_event_people(p_item uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not can_see_community(_item_community(p_item)) then raise exception 'yetki_yok' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', coalesce(p.display_name, p.username), 'avatar', p.avatar_url) order by v.created_at)
    from community_item_votes v join profiles p on p.id = v.user_id where v.item_id = p_item and v.choice = 1), '[]');
end $$;
-- Bir toplulukta en çok üç sabit paylaşım olur; dördüncü, en eskisini indirir.
create or replace function public.community_pin(p_item uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
declare c uuid := _item_community(p_item);
begin
  if c is null or not mfa_ok() or not is_community_manager(c) then raise exception 'yetki_yok' using errcode = '42501'; end if;
  update community_items set pinned_at = case when p_on then now() end where id = p_item;
  update community_items set pinned_at = null where community_id = c and pinned_at is not null and id not in (select id from community_items where community_id = c and pinned_at is not null order by pinned_at desc limit 3);
end $$;

-- Topluluk listesi: üye sayısı, son mesaj ve yaklaşan etkinlik.
create or replace function public.community_overview(p_ids uuid[]) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(c.id, jsonb_build_object(
    'members', (select count(*) from community_members m where m.community_id = c.id and m.status = 'active'),
    'faces', (select coalesce(jsonb_agg(jsonb_build_object('name', coalesce(f.display_name, f.username), 'avatar', f.avatar_url)), '[]') from (select p.* from community_members m join profiles p on p.id = m.user_id where m.community_id = c.id and m.status = 'active' order by m.created_at limit 4) f),
    'last', case when is_community_member(c.id) then (select jsonb_build_object('body', left(g.body, 160), 'by', coalesce(p.display_name, p.username), 'at', g.created_at, 'mine', g.user_id = auth.uid()) from community_messages g join profiles p on p.id = g.user_id where g.community_id = c.id order by g.created_at desc limit 1) end,
    'event', (select jsonb_build_object('body', left(i.body, 80), 'at', i.starts_at) from community_items i where i.community_id = c.id and i.kind = 'event' and not i.closed and i.starts_at > now() order by i.starts_at limit 1)
  )), '{}') from communities c where c.id = any(p_ids[1:100]) and (can_see_community(c.id) or (not coalesce(c.is_hidden, false) and auth.uid() is not null))
$$;

-- Bildirimler
create or replace function public.notify_community_item() returns trigger language plpgsql security definer set search_path = public as $$
declare n text; m record; o uuid;
begin
  if tg_table_name = 'community_items' then
    if new.kind <> 'event' then return null; end if;
    select name into n from communities where id = new.community_id;
    for m in select user_id from community_members where community_id = new.community_id and status = 'active' and user_id <> new.user_id limit 2000 loop
      perform _notify(m.user_id, new.user_id, 'community_event', null, n || ' topluluğunda etkinlik açtı: ' || left(new.body, 80));
    end loop;
  else
    select i.user_id, c.name into o, n from community_items i join communities c on c.id = i.community_id where i.id = new.item_id;
    perform _notify(o, new.user_id, 'community_comment', null, n || ' topluluğundaki paylaşımına yorum yaptı: ' || left(new.body, 80));
  end if;
  return null;
end $$;
revoke all on function public.notify_community_item() from public, anon, authenticated;
create trigger notify_item after insert on public.community_items for each row execute function public.notify_community_item();
create trigger notify_item after insert on public.community_item_comments for each row execute function public.notify_community_item();

create or replace function public.remind_community_events() returns int language plpgsql security definer set search_path = public as $$
declare i record; v int := 0;
begin
  for i in update community_items set reminded = true where kind = 'event' and not reminded and not closed and starts_at between now() and now() + interval '65 minutes' returning id, body, starts_at loop
    insert into notifications(user_id, actor_id, type, message)
      select user_id, null, 'community_reminder', left(i.body, 80) || ', bugün saat ' || to_char(i.starts_at at time zone 'Europe/Istanbul', 'HH24.MI') from community_item_votes where item_id = i.id and choice = 1;
    v := v + 1;
  end loop;
  return v;
end $$;

-- Takım sayfası: takipçi sayısı ve birkaç yüz.
create or replace function public.team_fans(p_names text[]) returns jsonb language sql stable security definer set search_path = public as $$
  with f as (select distinct t.user_id from user_favorite_teams t where lower(t.team) = any(select lower(x) from unnest(p_names[1:10]) x))
  select jsonb_build_object('count', (select count(*) from f), 'faces', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'name', coalesce(q.display_name, q.username), 'avatar', q.avatar_url)), '[]')
    from (select p.* from f join profiles p on p.id = f.user_id where p.frozen_at is null and not p.is_private and not blocked_between(p.id, auth.uid()) and p.id <> auth.uid() limit 12) q)) where auth.uid() is not null
$$;

create or replace function public.culture_stats() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(item_key, jsonb_build_object('people', n, 'rating', r, 'votes', v)), '{}') from (
    select item_key, count(*) filter (where saved) n, round(avg(rating)::numeric, 1) r, count(rating) v from culture_user_state group by 1) x where auth.uid() is not null
$$;

-- Şikâyet edilen yeni içerik türleri yönetimden kaldırılabilir.
create or replace function public.staff_remove(p_type text, p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare o uuid;
begin
  perform _need_staff(false);
  case p_type
    when 'community_item' then delete from community_items where id = p_id returning user_id into o;
    when 'community_comment' then delete from community_item_comments where id = p_id returning user_id into o;
    when 'community_message' then delete from community_messages where id = p_id returning user_id into o;
    when 'culture_review' then delete from culture_reviews where id = p_id returning user_id into o;
    else raise exception 'tur_yok' using errcode = '22023';
  end case;
  if o is null then raise exception 'icerik_yok' using errcode = 'P0002'; end if;
  insert into notifications(user_id, actor_id, type, message) values(o, auth.uid(), 'moderation', 'Bir paylaşımın yönetim tarafından kaldırıldı. İtiraz için Destek bölümünden yazabilirsin.');
  perform _staff_log('icerik_kaldirildi', p_type, p_id::text, '{}');
end $$;
create or replace function public.staff_communities(p_query text default '') returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform _need_staff(false);
  return coalesce((select jsonb_agg(x) from (
    select c.id, c.name, c.description, c.sport, c.is_private, c.is_hidden, c.created_at, c.avatar_url, coalesce(o.display_name, o.username) as owner,
      (select count(*) from community_members m where m.community_id = c.id and m.status = 'active') as members, (select count(*) from community_items i where i.community_id = c.id) as items, (select count(*) from community_messages g where g.community_id = c.id) as messages
    from communities c left join profiles o on o.id = c.created_by where coalesce(p_query, '') = '' or c.name ilike '%' || p_query || '%' order by c.created_at desc limit 100) x), '[]');
end $$;
create or replace function public.staff_community_delete(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare c communities;
begin
  perform _need_staff(true);
  delete from communities where id = p_id returning * into c;
  if c.id is null then raise exception 'topluluk_yok' using errcode = 'P0002'; end if;
  insert into notifications(user_id, actor_id, type, message) values(c.created_by, auth.uid(), 'moderation', c.name || ' topluluğu yönetim tarafından kapatıldı.');
  perform _staff_log('topluluk_silindi', 'community', p_id::text, jsonb_build_object('ad', c.name));
end $$;

do $$ declare f text; begin
  revoke all on function public.remind_community_events() from public, anon, authenticated;
  foreach f in array array['community_feed(uuid,text,timestamptz)','community_vote(uuid,int)','community_event_people(uuid)','community_pin(uuid,boolean)','community_overview(uuid[])','team_fans(text[])','culture_stats()','staff_remove(text,uuid)','staff_communities(text)','staff_community_delete(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  if exists(select 1 from pg_namespace where nspname = 'cron') then
    perform cron.schedule('topluluk-hatirlatma', '*/10 * * * *', 'select public.remind_community_events()');
  end if;
end $$;
