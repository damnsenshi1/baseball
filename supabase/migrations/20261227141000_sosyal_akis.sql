-- 1) Gönderide birden fazla fotoğraf ve sabit oran (akış yüklenirken zıplamasın)
alter table public.posts
  add column if not exists media_urls text[] not null default '{}' check (cardinality(media_urls) <= 10),
  add column if not exists media_ratio real check (media_ratio between 0.2 and 5),
  add column if not exists match_info jsonb check (match_info is null or length(match_info::text) < 1500);

-- 2) Akıştaki sayılar tek istekte ve doğru gelsin
create unique index if not exists post_reposts_pair_uq on public.post_reposts(post_id, user_id);
create index if not exists comment_likes_comment_idx on public.comment_likes(comment_id);
create or replace function public.feed_meta(p_ids uuid[])
returns table(post_id uuid, likes bigint, comments bigint, reposts bigint, liked boolean, reposted boolean, saved boolean)
language sql stable security invoker set search_path = public as $$
  select x.id,
    (select count(*) from post_likes l where l.post_id = x.id),
    (select count(*) from comments c where c.post_id = x.id),
    (select count(*) from post_reposts r where r.post_id = x.id),
    exists(select 1 from post_likes l where l.post_id = x.id and l.user_id = auth.uid()),
    exists(select 1 from post_reposts r where r.post_id = x.id and r.user_id = auth.uid()),
    exists(select 1 from post_bookmarks b where b.post_id = x.id and b.user_id = auth.uid())
  from unnest(p_ids[1:100]) as x(id)
$$;
revoke all on function public.feed_meta(uuid[]) from public, anon;
grant execute on function public.feed_meta(uuid[]) to authenticated, service_role;

-- 3) Hikâye beğenisi
create table if not exists public.story_likes (
  story_id uuid not null references public.stories(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (story_id, user_id)
);
alter table public.story_likes enable row level security;
revoke all on public.story_likes from anon;
grant select, insert, delete on public.story_likes to authenticated;
grant all on public.story_likes to service_role;
create policy story_likes_read on public.story_likes for select to authenticated using (
  user_id = auth.uid() or exists(select 1 from public.stories s where s.id = story_id and s.user_id = auth.uid()));
create policy story_likes_add on public.story_likes for insert to authenticated with check (
  user_id = auth.uid() and exists(select 1 from public.stories s where s.id = story_id));
create policy story_likes_remove on public.story_likes for delete to authenticated using (user_id = auth.uid());

-- 4) Bir olay = bir bildirim. Aynı işi yapan ikinci tetikleyiciler kalkar.
drop trigger if exists trg_notify_like on public.post_likes;
drop trigger if exists trg_notify_comment on public.comments;
drop trigger if exists trg_notify_follow on public.follows;
drop trigger if exists trg_notify_direct_message on public.direct_messages;
drop trigger if exists baseball_notify_dm on public.direct_messages; -- mesajın kendi ekranı ve kendi telefon bildirimi var

create or replace function public._notify(p_target uuid, p_actor uuid, p_type text, p_post uuid, p_message text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_target is null or p_actor is null or p_target = p_actor or public.blocked_between(p_target, p_actor) then return; end if;
  -- Beğeniyi kaldırıp yeniden basmak yeni bildirim üretmez.
  if p_type in ('like','repost','follow','comment_like','story_like') and exists(
    select 1 from notifications n where n.user_id = p_target and n.actor_id = p_actor and n.type = p_type
      and n.post_id is not distinct from p_post and n.created_at > now() - interval '1 day') then return; end if;
  insert into notifications(user_id, actor_id, type, post_id, message) values (p_target, p_actor, p_type, p_post, p_message);
end $$;
revoke all on function public._notify(uuid,uuid,text,uuid,text) from public, anon, authenticated;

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
drop trigger if exists baseball_notify_comment_like on public.comment_likes;
create trigger baseball_notify_comment_like after insert on public.comment_likes for each row execute function public.baseball_social_notification();
drop trigger if exists baseball_notify_story_like on public.story_likes;
create trigger baseball_notify_story_like after insert on public.story_likes for each row execute function public.baseball_social_notification();

-- Beğeni ya da takip geri alınınca okunmamış bildirimi de kalkar.
create or replace function public.clear_social_notification() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'follows' then
    delete from notifications where user_id = old.following_id and actor_id = old.follower_id and type = 'follow' and not is_read;
  else
    delete from notifications where actor_id = old.user_id and post_id = old.post_id and type = case tg_table_name when 'post_likes' then 'like' else 'repost' end and not is_read;
  end if;
  return old;
end $$;
drop trigger if exists clear_follow_notification on public.follows;
create trigger clear_follow_notification after delete on public.follows for each row execute function public.clear_social_notification();
drop trigger if exists clear_like_notification on public.post_likes;
create trigger clear_like_notification after delete on public.post_likes for each row execute function public.clear_social_notification();
drop trigger if exists clear_repost_notification on public.post_reposts;
create trigger clear_repost_notification after delete on public.post_reposts for each row execute function public.clear_social_notification();
revoke execute on function public.clear_social_notification() from public, anon;
revoke execute on function public.baseball_social_notification() from public, anon;

create or replace function public.notify_followers_on_new_post_r15() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_video boolean := lower(coalesce(new.topic,'')) = 'reels' or new.media_type = 'video';
begin
  if new.user_id is null or coalesce(new.is_hidden,false) or coalesce(new.visibility,'public') not in ('public','followers')
     or (new.scheduled_for is not null and new.scheduled_for > now() + interval '1 minute')
     or new.content like '[BASEBALL_QA_%' or new.content like 'QA-E2E-%' then return new; end if;
  insert into notifications(user_id, actor_id, type, post_id, message)
  select f.follower_id, new.user_id, case when v_video then 'following_reel' else 'following_post' end, new.id,
         case when v_video then 'yeni bir video paylaştı' else 'yeni bir gönderi paylaştı' end
    from follows f where f.following_id = new.user_id and f.follower_id <> new.user_id
     and not blocked_between(f.follower_id, new.user_id);
  return new;
end $$;
revoke execute on function public.notify_followers_on_new_post_r15() from public, anon;

-- 5) Engelleyince takip iki yönlü biter.
create or replace function public.after_block() returns trigger language plpgsql security definer set search_path = public as $$
begin
  delete from follows where (follower_id = new.blocker_id and following_id = new.blocked_id) or (follower_id = new.blocked_id and following_id = new.blocker_id);
  delete from notifications where user_id = new.blocker_id and actor_id = new.blocked_id;
  return new;
end $$;
revoke execute on function public.after_block() from public, anon;
drop trigger if exists after_block on public.blocks;
create trigger after_block after insert on public.blocks for each row execute function public.after_block();
