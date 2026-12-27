-- Gizlilik ayarları yalnızca telefonda saklanıyordu; artık sunucu uygular.
alter table public.profiles
  add column if not exists mention_policy text not null default 'everyone',
  add column if not exists show_online boolean not null default true;
update public.profiles set dm_policy = 'everyone' where dm_policy is null or dm_policy not in ('everyone','following','nobody');
alter table public.profiles add constraint profiles_dm_policy_check check (dm_policy in ('everyone','following','nobody'));
alter table public.profiles add constraint profiles_mention_policy_check check (mention_policy in ('everyone','following','nobody'));

-- 1) Gizli hesap: gönderi ve videolar yalnız takipçilere
create or replace function public.can_view(p_owner uuid, p_visibility text) returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and (p_owner = auth.uid() or (
    not public.blocked_between(p_owner, auth.uid()) and case coalesce(p_visibility,'public')
      when 'public' then not exists(select 1 from profiles where id = p_owner and is_private)
                         or exists(select 1 from follows where follower_id=auth.uid() and following_id=p_owner)
      when 'followers' then exists(select 1 from follows where follower_id=auth.uid() and following_id=p_owner)
      when 'close_friends' then exists(select 1 from close_friends where owner_id=p_owner and friend_id=auth.uid())
      else false end))
$$;

-- Gizli hesap takip isteği ister; açık hesaba dönünce bekleyen istekler kabul edilir.
create or replace function public.sync_private_account() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.is_private is distinct from old.is_private then
    new.follow_approval_required := new.is_private;
  elsif new.follow_approval_required is distinct from old.follow_approval_required then
    new.is_private := new.follow_approval_required;
  end if;
  if old.is_private and not new.is_private then
    insert into follows(follower_id, following_id) select requester_id, target_id from follow_requests where target_id = new.id and status = 'pending' on conflict do nothing;
    delete from follow_requests where target_id = new.id;
  end if;
  return new;
end $$;
revoke execute on function public.sync_private_account() from public, anon;
create trigger sync_private_account before update of is_private, follow_approval_required on public.profiles for each row execute function public.sync_private_account();
update public.profiles set is_private = true where follow_approval_required and not is_private;

-- Takip, gizli hesapta yalnız istek onayıyla oluşur (doğrudan ekleme kapalı).
create or replace function public.can_follow(p_target uuid) returns boolean language sql stable security definer set search_path = public as $$
  select not exists(select 1 from profiles where id = p_target and is_private)
$$;
revoke execute on function public.can_follow(uuid) from public, anon;
grant execute on function public.can_follow(uuid) to authenticated, service_role;
create policy follows_respect_private on public.follows as restrictive for insert to authenticated with check (public.can_follow(following_id));

-- 2) Kim mesaj atabilir. Sana daha önce yazmış birine her zaman yanıt verebilirsin.
create or replace function public.can_message(p_target uuid) returns boolean language sql stable security definer set search_path = public as $$
  select case coalesce((select dm_policy from profiles where id = p_target), 'everyone')
    when 'everyone' then true
    when 'following' then exists(select 1 from follows where follower_id = p_target and following_id = auth.uid())
    else false end
    or exists(select 1 from direct_messages where sender_id = p_target and receiver_id = auth.uid())
$$;
revoke execute on function public.can_message(uuid) from public, anon;
grant execute on function public.can_message(uuid) to authenticated, service_role;
create policy dm_respect_policy on public.direct_messages as restrictive for insert to authenticated with check (public.can_message(receiver_id));

-- 3) Kim etiketleyebilir; engellenen bildirim gönderemez
create or replace function public.send_mention_notifications(p_usernames text[], p_type text default 'mention', p_post_id uuid default null, p_message text default 'senden bahsetti')
returns integer language plpgsql security definer set search_path = public as $$
declare v_actor uuid := auth.uid(); v_type text := lower(trim(coalesce(p_type,'mention'))); v_count integer;
begin
  if v_actor is null then raise exception 'auth_required' using errcode='42501'; end if;
  if v_type not in ('mention','post_mention','comment_mention','story_mention','reel_mention') then v_type := 'mention'; end if;
  insert into notifications(user_id, actor_id, type, post_id, message)
  select p.id, v_actor, v_type, p_post_id, left(coalesce(nullif(trim(p_message),''),'senden bahsetti'),500)
    from profiles p
   where lower(p.username) in (select lower(trim(leading '@' from u)) from unnest(p_usernames[1:20]) u)
     and p.id <> v_actor and not blocked_between(p.id, v_actor)
     and (p.mention_policy = 'everyone' or (p.mention_policy = 'following' and exists(select 1 from follows where follower_id = p.id and following_id = v_actor)))
     and not exists(select 1 from notifications n where n.user_id = p.id and n.actor_id = v_actor and n.type = v_type
                    and n.post_id is not distinct from p_post_id and n.created_at > now() - interval '1 minute');
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke execute on function public.send_mention_notifications(text[],text,uuid,text) from public, anon;
