-- Gönderi: beğeni sayısını tek gönderide gizleme, düzenleme kaydı, yönetimin yorumları kapatması.
alter table public.posts
  add column if not exists likes_hidden boolean not null default false,
  add column if not exists comments_locked boolean not null default false,
  add column if not exists edited_at timestamptz;

create table public.post_edits(
  id bigint generated always as identity primary key,
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  changed text[] not null,
  created_at timestamptz not null default now()
);
create index post_edits_post on public.post_edits(post_id, created_at desc);
alter table public.post_edits enable row level security;
revoke all on public.post_edits from public, anon, authenticated;
grant all on public.post_edits to service_role;

create or replace function public.guard_post() returns trigger language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') then
    if tg_op = 'INSERT' then new.comments_locked := false; new.edited_at := null;
    else new.comments_locked := old.comments_locked; new.edited_at := old.edited_at; end if;
  end if;
  if tg_op = 'UPDATE' and (new.content is distinct from old.content or new.media_urls is distinct from old.media_urls or new.media_url is distinct from old.media_url) then
    new.edited_at := now();
  end if;
  return new;
end $$;
revoke all on function public.guard_post() from public, anon, authenticated;
drop trigger if exists zz_guard_post on public.posts;
create trigger zz_guard_post before insert or update on public.posts for each row execute function public.guard_post();

-- Neyin değiştiği yazılır, eski yazı ve fotoğraf saklanmaz.
create or replace function public.log_post_edit() returns trigger language plpgsql security definer set search_path = public as $$
declare v text[] := '{}';
begin
  if new.content is distinct from old.content then v := v || 'yazi'::text; end if;
  if new.media_urls is distinct from old.media_urls then
    if exists(select 1 from unnest(new.media_urls) x where x <> all(old.media_urls)) then v := v || 'fotograf_eklendi'::text; end if;
    if exists(select 1 from unnest(old.media_urls) x where x <> all(new.media_urls)) then v := v || 'fotograf_kaldirildi'::text; end if;
    if v <@ array['yazi'] then v := v || 'sira'::text; end if;
  end if;
  if new.cover_url is distinct from old.cover_url then v := v || 'kapak'::text; end if;
  if new.allow_comments <> old.allow_comments then v := v || (case when new.allow_comments then 'yorum_acildi' else 'yorum_kapandi' end)::text; end if;
  if new.comments_locked <> old.comments_locked then v := v || (case when new.comments_locked then 'yonetim_yorum_kapatti' else 'yonetim_yorum_acti' end)::text; end if;
  if new.likes_hidden <> old.likes_hidden then v := v || (case when new.likes_hidden then 'begeni_gizlendi' else 'begeni_acildi' end)::text; end if;
  if new.visibility is distinct from old.visibility then v := v || 'gorunurluk'::text; end if;
  if cardinality(v) > 0 then insert into post_edits(post_id, user_id, changed) values(new.id, coalesce(auth.uid(), new.user_id), v); end if;
  return null;
end $$;
revoke all on function public.log_post_edit() from public, anon, authenticated;
create trigger log_post_edit after update on public.posts for each row execute function public.log_post_edit();

drop policy if exists comments_need_post on public.comments;
create policy comments_need_post on public.comments as restrictive for insert to authenticated with check (
  exists(select 1 from public.posts p where p.id = post_id and not p.comments_locked and (p.allow_comments or p.user_id = auth.uid())));

create or replace function public.feed_meta(p_ids uuid[])
returns table(post_id uuid, likes bigint, comments bigint, reposts bigint, liked boolean, reposted boolean, saved boolean)
language sql stable security invoker set search_path = public as $$
  select x.id,
    case when exists(select 1 from posts p join profiles o on o.id = p.user_id where p.id = x.id and (o.hide_likes or p.likes_hidden) and o.id <> auth.uid()) then null
      else (select count(*) from post_likes l where l.post_id = x.id) end,
    (select count(*) from comments c where c.post_id = x.id),
    (select count(*) from post_reposts r where r.post_id = x.id),
    exists(select 1 from post_likes l where l.post_id = x.id and l.user_id = auth.uid()),
    exists(select 1 from post_reposts r where r.post_id = x.id and r.user_id = auth.uid()),
    exists(select 1 from post_bookmarks b where b.post_id = x.id and b.user_id = auth.uid())
  from unnest(p_ids[1:100]) as x(id)
$$;

-- Yönetim ------------------------------------------------------------------
create or replace function public._need_staff(p_admin boolean) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not mfa_ok() or coalesce((select app_role from profiles where id = auth.uid()), '') <> all(case when p_admin then array['admin','owner'] else array['moderator','admin','owner'] end) then
    raise exception 'yetki_yok' using errcode = '42501';
  end if;
end $$;
create or replace function public._staff_log(p_action text, p_type text, p_id text, p_details jsonb) returns void language sql security definer set search_path = public as $$
  insert into moderation_audit(staff_id, action, target_type, target_id, details) values(auth.uid(), p_action, p_type, p_id, p_details)
$$;

-- Yalnızca herkese açık gönderiler; gizli hesapların ve takipçilere özel paylaşımların içeriği burada görünmez.
create or replace function public.staff_posts(p_kind text default 'hepsi', p_query text default '', p_before timestamptz default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform _need_staff(false);
  return coalesce((select jsonb_agg(x order by x.created_at desc) from (
    select p.id, p.created_at, left(p.content, 220) as text, p.media_type, case when p.media_type = 'video' then coalesce(p.cover_url, '') else coalesce(p.media_url, '') end as image,
      cardinality(p.media_urls) as photos, p.allow_comments, p.comments_locked, p.likes_hidden, p.edited_at, o.username, o.display_name,
      (select count(*) from comments c where c.post_id = p.id) as comments, (select count(*) from post_likes l where l.post_id = p.id) as likes,
      (select e.changed from post_edits e where e.post_id = p.id order by e.created_at desc limit 1) as last_edit
    from posts p join profiles o on o.id = p.user_id
    where p.visibility = 'public' and not p.is_hidden and not o.is_private and (p.scheduled_for is null or p.scheduled_for <= now())
      and (p_before is null or p.created_at < p_before)
      and case p_kind when 'video' then p.media_type = 'video' when 'foto' then cardinality(p.media_urls) > 0 and p.media_type <> 'video'
        when 'duzenlenen' then p.edited_at is not null when 'kapali' then p.comments_locked or not p.allow_comments else true end
      and (coalesce(p_query, '') = '' or p.content ilike '%' || p_query || '%' or o.username ilike '%' || p_query || '%')
    order by p.created_at desc limit 30) x), '[]'::jsonb);
end $$;
create or replace function public.staff_lock_comments(p_post uuid, p_locked boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  perform _need_staff(false);
  update posts set comments_locked = p_locked where id = p_post;
  if not found then raise exception 'gonderi_yok' using errcode = 'P0002'; end if;
  perform _staff_log(case when p_locked then 'yorumlar_kapatildi' else 'yorumlar_acildi' end, 'post', p_post::text, '{}');
end $$;

create or replace function public.staff_shop() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform _need_staff(true);
  return jsonb_build_object(
    'items', (select jsonb_agg(jsonb_build_object('code', i.code, 'slot', i.slot, 'name', i.name, 'price', i.price, 'now', _shop_price(i.code), 'rarity', i.rarity, 'active', i.active, 'plus', i.plus_only,
      'sold', (select count(*) from store_inventory_v24_2 v where v.item_code = i.code)) order by i.sort) from shop_items i),
    'points', (select coalesce(sum(bp), 0) from user_game_stats),
    'prizes', (select coalesce(jsonb_agg(jsonb_build_object('week', w.week, 'game', w.game, 'place', w.place, 'bp', w.bp, 'name', coalesce(o.display_name, o.username)) order by w.week desc, w.game, w.place), '[]')
      from (select * from weekly_prizes order by week desc, game, place limit 36) w join profiles o on o.id = w.user_id));
end $$;
create or replace function public.staff_shop_set(p_code text, p_price int, p_active boolean) returns void language plpgsql security definer set search_path = public as $$
declare o shop_items;
begin
  perform _need_staff(true);
  if p_price not between 0 and 100000 then raise exception 'fiyat_gecersiz' using errcode = '22023'; end if;
  select * into o from shop_items where code = p_code for update;
  if not found then raise exception 'urun_yok' using errcode = 'P0002'; end if;
  update shop_items set price = p_price, active = p_active where code = p_code;
  perform _staff_log('magaza_urunu', 'shop_item', p_code, jsonb_build_object('eski_fiyat', o.price, 'fiyat', p_price, 'satista', p_active));
end $$;
-- Puan ekleme ve geri alma: yalnızca kurucu, her işlem kayda geçer.
create or replace function public.staff_points(p_user uuid, p_amount int) returns int language plpgsql security definer set search_path = public as $$
declare v int;
begin
  perform _need_staff(true);
  if (select app_role from profiles where id = auth.uid()) <> 'owner' then raise exception 'yetki_yok' using errcode = '42501'; end if;
  if p_amount = 0 or abs(p_amount) > 5000 then raise exception 'miktar_gecersiz' using errcode = '22023'; end if;
  insert into user_game_stats(user_id) values(p_user) on conflict do nothing;
  update user_game_stats set bp = greatest(bp + p_amount, 0) where user_id = p_user returning bp into v;
  perform _staff_log('puan', 'user', p_user::text, jsonb_build_object('miktar', p_amount, 'yeni', v));
  return v;
end $$;

create or replace function public.staff_quiz(p_kind text, p_query text default '', p_offset int default 0) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform _need_staff(true);
  return jsonb_build_object('total', (select count(*) from quiz_questions where kind = p_kind and (expires_at is null or expires_at > now())),
    'rows', coalesce((select jsonb_agg(x) from (select id, question, answer, wrong, expires_at, created_at from quiz_questions
      where kind = p_kind and (expires_at is null or expires_at > now()) and (coalesce(p_query, '') = '' or question ilike '%' || p_query || '%' or answer ilike '%' || p_query || '%')
      order by created_at desc, id limit 40 offset greatest(p_offset, 0)) x), '[]'::jsonb));
end $$;
create or replace function public.staff_quiz_save(p_id uuid, p_kind text, p_question text, p_answer text, p_wrong text[]) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  perform _need_staff(true);
  if trim(p_answer) = '' or exists(select 1 from unnest(p_wrong) w where trim(w) = '') then raise exception 'bos_secenek' using errcode = '22023'; end if;
  if p_id is null then insert into quiz_questions(kind, question, answer, wrong) values(p_kind, trim(p_question), trim(p_answer), p_wrong) returning id into v;
  else update quiz_questions set question = trim(p_question), answer = trim(p_answer), wrong = p_wrong where id = p_id returning id into v; end if;
  if v is null then raise exception 'soru_yok' using errcode = 'P0002'; end if;
  perform _staff_log('soru_kaydi', 'quiz', v::text, jsonb_build_object('soru', p_question));
  return v;
end $$;
create or replace function public.staff_quiz_delete(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare q text;
begin
  perform _need_staff(true);
  delete from quiz_questions where id = p_id returning question into q;
  if q is null then raise exception 'soru_yok' using errcode = 'P0002'; end if;
  perform _staff_log('soru_silindi', 'quiz', p_id::text, jsonb_build_object('soru', q));
end $$;

create or replace function public.staff_scores(p_game text) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform _need_staff(true);
  return coalesce((select jsonb_agg(x) from (
    select s.id, s.score, s.bp, s.finished_at, round(extract(epoch from s.finished_at - s.started_at))::int as seconds, coalesce(o.display_name, o.username) as name, s.user_id
    from game_sessions s join profiles o on o.id = s.user_id
    where s.game = p_game and s.score > 0 and s.finished_at >= (_week_start()::timestamp at time zone 'Europe/Istanbul')
    order by case when p_game = 'refleks' then s.score else -s.score end, s.finished_at limit 50) x), '[]'::jsonb);
end $$;
-- Skoru siler, o oyundan gelen puanı da geri alır.
create or replace function public.staff_score_delete(p_session uuid) returns void language plpgsql security definer set search_path = public as $$
declare s game_sessions;
begin
  perform _need_staff(true);
  delete from game_sessions where id = p_session returning * into s;
  if s.id is null then raise exception 'skor_yok' using errcode = 'P0002'; end if;
  update user_game_stats set bp = greatest(bp - s.bp, 0) where user_id = s.user_id;
  perform _staff_log('skor_silindi', 'game', s.user_id::text, jsonb_build_object('oyun', s.game, 'skor', s.score, 'puan', s.bp));
end $$;

do $$ declare f text; begin
  foreach f in array array['_need_staff(boolean)','_staff_log(text,text,text,jsonb)'] loop execute format('revoke all on function public.%s from public, anon, authenticated', f); end loop;
  foreach f in array array['staff_posts(text,text,timestamptz)','staff_lock_comments(uuid,boolean)','staff_shop()','staff_shop_set(text,int,boolean)','staff_points(uuid,int)','staff_quiz(text,text,int)','staff_quiz_save(uuid,text,text,text,text[])','staff_quiz_delete(uuid)','staff_scores(text)','staff_score_delete(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
