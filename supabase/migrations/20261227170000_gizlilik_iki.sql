-- Gizliliğin ikinci bölümü: kısıtlama, hikâye gizleme, yorum süzgeci, mesaj istekleri, hesap dondurma, iki adımlı giriş.
alter table public.profiles
  add column if not exists hide_likes boolean not null default false,
  add column if not exists read_receipts boolean not null default true,
  add column if not exists frozen_at timestamptz;

create table public.user_restrictions (owner_id uuid not null references auth.users(id) on delete cascade, target_id uuid not null references auth.users(id) on delete cascade, created_at timestamptz not null default now(), primary key (owner_id, target_id), check (owner_id <> target_id));
create table public.story_hidden_from (owner_id uuid not null references auth.users(id) on delete cascade, viewer_id uuid not null references auth.users(id) on delete cascade, created_at timestamptz not null default now(), primary key (owner_id, viewer_id), check (owner_id <> viewer_id));
create table public.comment_filters (user_id uuid primary key references auth.users(id) on delete cascade, words text[] not null default '{}' check (cardinality(words) <= 100), hide_offensive boolean not null default true, updated_at timestamptz not null default now());
create table public.dm_accepted (user_id uuid not null references auth.users(id) on delete cascade, peer_id uuid not null references auth.users(id) on delete cascade, created_at timestamptz not null default now(), primary key (user_id, peer_id));
do $$ declare r record; begin
  for r in select * from (values ('user_restrictions','owner_id'),('story_hidden_from','owner_id'),('comment_filters','user_id'),('dm_accepted','user_id')) v(t,c) loop
    execute format('alter table public.%I enable row level security', r.t);
    execute format('revoke all on public.%I from anon', r.t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', r.t);
    execute format('grant all on public.%I to service_role', r.t);
    execute format('create policy own on public.%I for all to authenticated using (%I = auth.uid()) with check (%I = auth.uid())', r.t, r.c, r.c);
  end loop;
end $$;

-- 1) Dondurulan hesap ve içeriği kimseye görünmez.
create or replace function public.can_view(p_owner uuid, p_visibility text) returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and (p_owner = auth.uid() or (
    not public.blocked_between(p_owner, auth.uid()) and not exists(select 1 from profiles where id = p_owner and frozen_at is not null)
    and case coalesce(p_visibility,'public')
      when 'public' then not exists(select 1 from profiles where id = p_owner and is_private)
                         or exists(select 1 from follows where follower_id=auth.uid() and following_id=p_owner)
      when 'followers' then exists(select 1 from follows where follower_id=auth.uid() and following_id=p_owner)
      when 'close_friends' then exists(select 1 from close_friends where owner_id=p_owner and friend_id=auth.uid())
      else false end))
$$;
create policy profiles_not_frozen on public.profiles as restrictive for select to authenticated using (frozen_at is null or id = auth.uid() or public.is_staff());

-- 2) Gizli hesabın takipçileri, beğenileri ve öne çıkanları da gizlidir.
drop policy if exists follows_read on public.follows;
drop policy if exists follows_select_final on public.follows;
create policy follows_visible on public.follows for select to authenticated using (
  follower_id = auth.uid() or following_id = auth.uid() or (public.can_view(following_id, 'public') and public.can_view(follower_id, 'public')));
drop policy if exists likes_select on public.post_likes;
drop policy if exists read on public.post_likes;
create policy likes_visible on public.post_likes for select to authenticated using (user_id = auth.uid() or exists(select 1 from public.posts p where p.id = post_id));
drop policy if exists post_reposts_read on public.post_reposts;
drop policy if exists repost_read on public.post_reposts;
drop policy if exists reposts_read on public.post_reposts;
create policy reposts_visible on public.post_reposts for select to authenticated using (user_id = auth.uid() or (public.can_view(user_id, 'public') and exists(select 1 from public.posts p where p.id = post_id)));
drop policy if exists baseball_final_comment_likes_read on public.comment_likes;
drop policy if exists comment_likes_read on public.comment_likes;
create policy comment_likes_visible on public.comment_likes for select to authenticated using (user_id = auth.uid() or exists(select 1 from public.comments c where c.id = comment_id));
drop policy if exists v23r_highlights_read on public.story_highlights;
create policy highlights_visible on public.story_highlights for select to authenticated using (public.can_view(user_id, 'public'));
drop policy if exists v23r_highlight_items_read on public.story_highlight_items;
create policy highlight_items_visible on public.story_highlight_items for select to authenticated using (exists(select 1 from public.story_highlights h where h.id = highlight_id));
drop policy if exists v23r_tags_read on public.post_tags;
create policy tags_visible on public.post_tags for select to authenticated using (exists(select 1 from public.posts p where p.id = post_id));

-- Sayılar gizli hesapta da görünür, isimler görünmez.
create or replace function public.profile_stats(p_user uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when auth.uid() is null or blocked_between(p_user, auth.uid()) then '{"posts":0,"followers":0,"following":0}'::jsonb else jsonb_build_object(
    'posts', (select count(*) from posts where user_id = p_user and not is_hidden and (scheduled_for is null or scheduled_for <= now()) and (p_user = auth.uid() or visibility in ('public','followers'))),
    'followers', (select count(*) from follows f join profiles p on p.id = f.follower_id where f.following_id = p_user and p.frozen_at is null),
    'following', (select count(*) from follows f join profiles p on p.id = f.following_id where f.follower_id = p_user and p.frozen_at is null),
    'follows_me', p_user <> auth.uid() and exists(select 1 from follows where follower_id = p_user and following_id = auth.uid()),
    'mutual', case when p_user = auth.uid() then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'avatar', x.avatar_url)) from (
        select p.id, coalesce(nullif(trim(p.display_name),''), p.username) as name, p.avatar_url from follows a join follows b on b.follower_id = a.following_id and b.following_id = p_user join profiles p on p.id = a.following_id
        where a.follower_id = auth.uid() and a.following_id <> p_user and p.frozen_at is null order by b.created_at desc limit 3) x), '[]'::jsonb) end,
    'mutual_count', case when p_user = auth.uid() then 0 else (select count(*) from follows a join follows b on b.follower_id = a.following_id and b.following_id = p_user where a.follower_id = auth.uid() and a.following_id <> p_user) end) end
$$;
revoke all on function public.profile_stats(uuid) from public, anon;
grant execute on function public.profile_stats(uuid) to authenticated, service_role;

-- 3) Hikâye seçilen kişilerden gizlenir; o kişiye söylenmez.
create or replace function public.story_open_to_me(p_owner uuid) returns boolean language sql stable security definer set search_path = public as $$
  select not exists(select 1 from story_hidden_from where owner_id = p_owner and viewer_id = auth.uid())
$$;
revoke all on function public.story_open_to_me(uuid) from public, anon;
grant execute on function public.story_open_to_me(uuid) to authenticated, service_role;
create policy stories_not_hidden on public.stories as restrictive for select to authenticated using (user_id = auth.uid() or public.story_open_to_me(user_id));

-- 4) Yorum süzgeci. Gizlenen yorumu yalnızca yazan ve gönderi sahibi görür.
alter table public.comments add column if not exists hidden_reason text check (hidden_reason in ('filter','restricted'));
create or replace function public.comment_matches(p_text text, p_words text[]) returns boolean language sql immutable set search_path = public as $$
  select exists(select 1 from unnest(p_words) w where length(btrim(w)) > 1 and
    lower(translate(p_text, 'İI', 'iı')) ~ ('(^|[^[:alnum:]])' || regexp_replace(lower(translate(btrim(w), 'İI', 'iı')), '([^[:alnum:][:space:]])', '\\\1', 'g')))
$$;
create or replace function public.filter_comment() returns trigger language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_words text[]; v_offensive boolean;
begin
  if tg_op = 'UPDATE' and new.content is not distinct from old.content then
    if current_setting('baseball.approve', true) is distinct from 'evet' then new.hidden_reason := old.hidden_reason; end if;
    return new;
  end if;
  new.hidden_reason := null;
  select user_id into v_owner from posts where id = new.post_id;
  if v_owner is null or v_owner = new.user_id then return new; end if;
  if exists(select 1 from user_restrictions where owner_id = v_owner and target_id = new.user_id) then new.hidden_reason := 'restricted'; return new; end if;
  select words, hide_offensive into v_words, v_offensive from comment_filters where user_id = v_owner;
  if comment_matches(new.content, coalesce(v_words, '{}')) or (coalesce(v_offensive, true) and
      lower(translate(new.content, 'İI', 'iı')) ~ '(^|[^[:alnum:]])((orospu|siktir|sikeyim|sikerim|amına ?ko|amcık|yarrak|kahpe|pezevenk|şerefsiz|puşt)|(piç|göt|ibne|gavat|amk|aq|oç|fuck|bitch)([^[:alnum:]]|$))') then
    new.hidden_reason := 'filter';
  end if;
  return new;
end $$;
revoke all on function public.filter_comment() from public, anon, authenticated;
create trigger filter_comment before insert or update on public.comments for each row execute function public.filter_comment();
create or replace function public.is_frozen(p_user uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from profiles where id = p_user and frozen_at is not null)
$$;
revoke all on function public.is_frozen(uuid) from public, anon;
grant execute on function public.is_frozen(uuid) to authenticated, service_role;
create policy comments_not_frozen on public.comments as restrictive for select to authenticated using (user_id = auth.uid() or not public.is_frozen(user_id));
create policy comments_not_hidden on public.comments as restrictive for select to authenticated using (
  hidden_reason is null or user_id = auth.uid() or public.is_staff() or exists(select 1 from public.posts p where p.id = post_id and p.user_id = auth.uid()));
create or replace function public.approve_comment(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from comments c join posts p on p.id = c.post_id where c.id = p_id and p.user_id = auth.uid()) then raise exception 'yetki_yok' using errcode = '42501'; end if;
  perform set_config('baseball.approve', 'evet', true);
  update comments set hidden_reason = null where id = p_id;
  perform set_config('baseball.approve', '', true);
end $$;
revoke all on function public.approve_comment(uuid) from public, anon;
grant execute on function public.approve_comment(uuid) to authenticated;
create or replace function public.baseball_social_notification() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_parent uuid; v_post uuid;
begin
  if tg_table_name = 'follows' then
    perform _notify(new.following_id, new.follower_id, 'follow', null, 'seni takip etmeye başladı');
  elsif tg_table_name = 'post_likes' then
    select user_id into v_owner from posts where id = new.post_id;
    perform _notify(v_owner, new.user_id, 'like', new.post_id, 'gönderini beğendi');
  elsif tg_table_name = 'post_reposts' then
    select user_id into v_owner from posts where id = new.post_id;
    perform _notify(v_owner, new.user_id, 'repost', new.post_id, 'gönderini yeniden paylaştı');
  elsif tg_table_name = 'comments' then
    if new.hidden_reason is not null then return new; end if;
    select user_id into v_owner from posts where id = new.post_id;
    if new.parent_id is not null then select user_id into v_parent from comments where id = new.parent_id; end if;
    perform _notify(v_parent, new.user_id, 'comment_reply', new.post_id, 'yorumuna yanıt verdi: ' || left(new.content, 120));
    if v_owner is distinct from v_parent then
      perform _notify(v_owner, new.user_id, 'comment', new.post_id, 'yorum yaptı: ' || left(new.content, 120));
    end if;
  elsif tg_table_name = 'comment_likes' then
    select c.user_id, c.post_id into v_owner, v_post from comments c where c.id = new.comment_id;
    perform _notify(v_owner, new.user_id, 'comment_like', v_post, 'yorumunu beğendi');
  elsif tg_table_name = 'story_likes' then
    select user_id into v_owner from stories where id = new.story_id;
    perform _notify(v_owner, new.user_id, 'story_like', null, 'hikâyeni beğendi');
  end if;
  return new;
end $$;
revoke execute on function public.baseball_social_notification() from public, anon;

-- 5) Mesaj istekleri: takip etmediğin ve hiç yazmadığın kişinin mesajı ayrı kutuya düşer.
create or replace function public.is_dm_request(p_owner uuid, p_peer uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from user_restrictions where owner_id = p_owner and target_id = p_peer) or not (
    exists(select 1 from follows where follower_id = p_owner and following_id = p_peer)
    or exists(select 1 from dm_accepted where user_id = p_owner and peer_id = p_peer)
    or exists(select 1 from direct_messages where sender_id = p_owner and receiver_id = p_peer))
$$;
revoke all on function public.is_dm_request(uuid, uuid) from public, anon, authenticated;
create or replace function public.my_dm_requests() returns setof uuid language sql stable security definer set search_path = public as $$
  select x.sender_id from (select distinct sender_id from direct_messages where receiver_id = auth.uid()) x where is_dm_request(auth.uid(), x.sender_id)
$$;
revoke all on function public.my_dm_requests() from public, anon;
grant execute on function public.my_dm_requests() to authenticated;
create or replace function public.enqueue_direct_message_push() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_name text; v_body text := coalesce(new.body::text,'');
begin
  if new.receiver_id is null or new.sender_id is null or new.receiver_id = new.sender_id or v_body like '::react::%' or v_body like '[BASEBALL_QA_%'
     or not public._push_type_enabled(new.receiver_id, 'dm') then return new; end if;
  -- Kısıtlanan kişiden bildirim gelmez; istekte yalnızca ilk mesaj, içeriği yazılmadan haber verilir.
  if exists(select 1 from user_restrictions where owner_id = new.receiver_id and target_id = new.sender_id) then return new; end if;
  if is_dm_request(new.receiver_id, new.sender_id) then
    if exists(select 1 from direct_messages where sender_id = new.sender_id and receiver_id = new.receiver_id and id <> new.id and created_at > now() - interval '1 day') then return new; end if;
    select coalesce(nullif(trim(display_name),''), nullif(trim(username),''), 'Biri') into v_name from profiles where id = new.sender_id;
    insert into push_outbox(user_id, source_table, source_id, title, body, data)
    values (new.receiver_id, 'direct_messages', new.id::text, 'Mesaj isteği', v_name || ' sana yazmak istiyor.', jsonb_build_object('type','dm_request','peer_id',new.sender_id::text,'route','/messages'))
    on conflict (source_table, source_id, user_id) do nothing;
    return new;
  end if;
  select coalesce(nullif(trim(display_name),''), nullif(trim(username),''), 'Yeni mesaj') into v_name from profiles where id = new.sender_id;
  v_body := trim(regexp_replace(v_body, '^::reply::[^:]+::', ''));
  if v_body like 'baseball://post/%' then
    v_body := coalesce('Bir gönderi yolladı: ' || nullif(btrim(substr(v_body, nullif(position(E'\n' in v_body),0)), E' \n'),''), 'Bir gönderi yolladı');
  elsif v_body = '' then
    v_body := case when new.media_type::text = 'audio' then 'Sesli mesaj' when new.media_type::text = 'video' then 'Video' when coalesce(new.media_url::text,'') <> '' then 'Fotoğraf' else 'Yeni mesaj' end;
  end if;
  insert into push_outbox(user_id, source_table, source_id, title, body, data)
  values (new.receiver_id, 'direct_messages', new.id::text, coalesce(v_name,'Yeni mesaj'), left(v_body,180),
    jsonb_build_object('type','dm','message_id',new.id::text,'peer_id',new.sender_id::text,'route','/messages/' || new.sender_id))
  on conflict (source_table, source_id, user_id) do nothing;
  return new;
end $$;

-- "Görüldü": kapatan, isteği kabul etmeyen ya da kısıtlayan kişinin okuduğu karşıya gösterilmez.
alter table public.direct_messages add column if not exists receipt boolean not null default false;
alter table public.direct_messages disable trigger user;
update public.direct_messages set receipt = is_read where is_read;
alter table public.direct_messages enable trigger user;
create or replace function public.set_receipt() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then new.receipt := false;
  elsif new.is_read and not old.is_read then
    new.receipt := coalesce((select read_receipts from profiles where id = new.receiver_id), true) and not is_dm_request(new.receiver_id, new.sender_id);
  else new.receipt := old.receipt; end if;
  return new;
end $$;
revoke all on function public.set_receipt() from public, anon, authenticated;
create trigger zz_set_receipt before insert or update on public.direct_messages for each row execute function public.set_receipt();

-- 6) Açık oturumlar
create or replace function public.my_sessions() returns table(id uuid, created_at timestamptz, last_seen timestamptz, agent text, is_current boolean)
language sql stable security definer set search_path = public as $$
  select s.id, s.created_at, greatest(s.updated_at, s.refreshed_at at time zone 'utc'), left(s.user_agent, 200), s.id::text = (auth.jwt() ->> 'session_id')
  from auth.sessions s where s.user_id = auth.uid() order by 5 desc, 3 desc nulls last
$$;
create or replace function public.end_session(p_id uuid) returns void language sql security definer set search_path = public as $$
  delete from auth.sessions where id = p_id and user_id = auth.uid()
$$;
revoke all on function public.my_sessions() from public, anon;
revoke all on function public.end_session(uuid) from public, anon;
grant execute on function public.my_sessions(), public.end_session(uuid) to authenticated;

-- Beğeni sayısını gizleyen kişinin gönderilerinde sayı yalnızca kendisine gider (null: gizli).
create or replace function public.feed_meta(p_ids uuid[])
returns table(post_id uuid, likes bigint, comments bigint, reposts bigint, liked boolean, reposted boolean, saved boolean)
language sql stable security invoker set search_path = public as $$
  select x.id,
    case when exists(select 1 from posts p join profiles o on o.id = p.user_id where p.id = x.id and o.hide_likes and o.id <> auth.uid()) then null
      else (select count(*) from post_likes l where l.post_id = x.id) end,
    (select count(*) from comments c where c.post_id = x.id),
    (select count(*) from post_reposts r where r.post_id = x.id),
    exists(select 1 from post_likes l where l.post_id = x.id and l.user_id = auth.uid()),
    exists(select 1 from post_reposts r where r.post_id = x.id and r.user_id = auth.uid()),
    exists(select 1 from post_bookmarks b where b.post_id = x.id and b.user_id = auth.uid())
  from unnest(p_ids[1:100]) as x(id)
$$;

-- 7) İki adımlı girişi açan kişinin hesabına, ikinci adım geçilmeden veri verilmez.
create or replace function public.mfa_ok() returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2' or not exists(select 1 from auth.mfa_factors where user_id = auth.uid() and status = 'verified')
$$;
revoke all on function public.mfa_ok() from public, anon;
grant execute on function public.mfa_ok() to authenticated, service_role;
do $$ declare t text; begin
  for t in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity loop
    execute format('create policy mfa_gate on public.%I as restrictive for all to authenticated using ((select public.mfa_ok())) with check ((select public.mfa_ok()))', t);
  end loop;
end $$;
