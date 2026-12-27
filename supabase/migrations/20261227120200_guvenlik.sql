-- BASEBALL güvenlik sıkılaştırması
create or replace function public.blocked_between(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from blocks where (blocker_id=a and blocked_id=b) or (blocker_id=b and blocked_id=a))
$$;
create or replace function public.can_view(p_owner uuid, p_visibility text) returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and (p_owner = auth.uid() or (
    not public.blocked_between(p_owner, auth.uid()) and case coalesce(p_visibility,'public')
      when 'public' then true
      when 'followers' then exists(select 1 from follows where follower_id=auth.uid() and following_id=p_owner)
      when 'close_friends' then exists(select 1 from close_friends where owner_id=p_owner and friend_id=auth.uid())
      else false end))
$$;

-- 1) Yetki ve puan alanlarını kullanıcı değiştiremez (sunucu fonksiyonları değiştirebilir)
create or replace function public.guard_profile() returns trigger language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated','anon') then return new; end if;
  if tg_op = 'INSERT' then
    new.app_role:='user'; new.is_moderator:=false; new.xp:=0; new.bp:=0; new.level:=1; new.streak:=0; new.prediction_accuracy:=0;
  else
    new.app_role:=old.app_role; new.is_moderator:=old.is_moderator; new.xp:=old.xp; new.bp:=old.bp;
    new.level:=old.level; new.streak:=old.streak; new.prediction_accuracy:=old.prediction_accuracy;
  end if;
  return new;
end $$;
drop trigger if exists guard_profile on public.profiles;
create trigger guard_profile before insert or update on public.profiles for each row execute function public.guard_profile();

create or replace function public.guard_game_stats() returns trigger language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated','anon') then return new; end if;
  if tg_op = 'INSERT' then
    new.xp:=0; new.bp:=0; new.streak:=0; new.best_reaction_ms:=0; new.quiz_best:=0; new.games_played:=0; new.last_active_date:=null;
  else
    new.xp:=old.xp; new.bp:=old.bp; new.streak:=old.streak; new.best_reaction_ms:=old.best_reaction_ms;
    new.quiz_best:=old.quiz_best; new.games_played:=old.games_played; new.last_active_date:=old.last_active_date;
  end if;
  return new;
end $$;
drop trigger if exists guard_game_stats on public.user_game_stats;
create trigger guard_game_stats before insert or update on public.user_game_stats for each row execute function public.guard_game_stats();

-- Ödül yalnızca gerçekten yapılmış iş için verilir; miktarlar aynı.
create or replace function public.award_activity(activity text, event_key text) returns void
language plpgsql security definer set search_path to 'public' as $$
declare vx int:=0; vb int:=0; inserted_count int:=0; ref text:=split_part(event_key,':',2); ok boolean:=false;
begin
 if auth.uid() is null then return; end if;
 if split_part(event_key,':',1) is distinct from activity then return; end if;
 if activity='post' then vx:=20; vb:=5; ok:=exists(select 1 from posts p where p.id::text=ref and p.user_id=auth.uid());
 elsif activity='comment' then vx:=8; vb:=2; ok:=exists(select 1 from comments c where c.id::text=ref and c.user_id=auth.uid());
 elsif activity='like' then vx:=2; vb:=0; ok:=exists(select 1 from post_likes l where l.post_id::text=ref and l.user_id=auth.uid());
 else return; end if;
 if not ok then return; end if;
 insert into public.user_activity_rewards(user_id,event_key,activity,xp_awarded,bp_awarded)
 values(auth.uid(),event_key,activity,vx,vb) on conflict do nothing;
 get diagnostics inserted_count = row_count;
 if inserted_count=0 then return; end if;
 insert into public.user_game_stats(user_id,xp,bp,last_active_date)
 values(auth.uid(),vx,vb,current_date)
 on conflict(user_id) do update set
 xp=user_game_stats.xp+vx,bp=user_game_stats.bp+vb,
 streak=case when user_game_stats.last_active_date=current_date then user_game_stats.streak when user_game_stats.last_active_date=current_date-1 then user_game_stats.streak+1 else 1 end,
 last_active_date=current_date,updated_at=now();
end $$;

-- 2) Gönderi, yorum ve hikâye görünürlüğü; engelleme
drop policy if exists posts_select on public.posts;
drop policy if exists read on public.posts;
create policy posts_visible on public.posts for select to authenticated using (
  user_id = auth.uid() or (not is_hidden and (scheduled_for is null or scheduled_for <= now()) and public.can_view(user_id, visibility)));
drop policy if exists comments_read on public.comments;
drop policy if exists read on public.comments;
create policy comments_visible on public.comments for select to authenticated using (
  user_id = auth.uid() or (not public.blocked_between(user_id, auth.uid()) and exists(select 1 from public.posts p where p.id = post_id)));
create policy comments_need_post on public.comments as restrictive for insert to authenticated with check (
  exists(select 1 from public.posts p where p.id = post_id and (p.allow_comments or p.user_id = auth.uid())));
drop policy if exists stories_read_authenticated on public.stories;
drop policy if exists baseball_final_stories_read on public.stories;
create policy stories_visible on public.stories for select to authenticated using (public.can_view(user_id, visibility));

-- 3) Mesajlar: engellenen yazamaz, alıcı mesajın içeriğini değiştiremez
create policy dm_not_blocked on public.direct_messages as restrictive for insert to authenticated with check (not public.blocked_between(sender_id, receiver_id));
create policy follows_not_blocked on public.follows as restrictive for insert to authenticated with check (not public.blocked_between(follower_id, following_id));
create policy notifications_not_blocked on public.notifications as restrictive for insert to authenticated with check (not public.blocked_between(user_id, actor_id));
create or replace function public.guard_direct_message() returns trigger language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated','anon') then return new; end if;
  new.id:=old.id; new.sender_id:=old.sender_id; new.receiver_id:=old.receiver_id; new.body:=old.body; new.media_url:=old.media_url;
  new.media_type:=old.media_type; new.duration_ms:=old.duration_ms; new.reply_to_id:=old.reply_to_id; new.created_at:=old.created_at;
  return new;
end $$;
drop trigger if exists guard_direct_message on public.direct_messages;
create trigger guard_direct_message before update on public.direct_messages for each row execute function public.guard_direct_message();

-- 4) Topluluk: kimse kendine yönetici rolü veremez, gizli topluluğa onaysız giremez
create or replace function public.guard_community_member() returns trigger language plpgsql set search_path = public as $$
declare v_private boolean; v_owner uuid;
begin
  if current_user not in ('authenticated','anon') then return new; end if;
  select is_private, created_by into v_private, v_owner from public.communities where id = new.community_id;
  if v_owner = auth.uid() or public.is_community_manager(new.community_id) then
    if new.role = 'owner' and new.user_id is distinct from v_owner then new.role := 'member'; end if;
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.role := 'member';
    if coalesce(v_private, true) then new.status := 'pending'; end if;
  else
    new.role := old.role; new.status := old.status; new.community_id := old.community_id; new.user_id := old.user_id;
  end if;
  return new;
end $$;
drop trigger if exists guard_community_member on public.community_members;
create trigger guard_community_member before insert or update on public.community_members for each row execute function public.guard_community_member();

-- 5) Giriş yapmamış kişi yalnızca güncelleme bilgisini okuyabilir
revoke all on all tables in schema public from anon;
grant select on public.app_releases to anon;
drop policy if exists profiles_select on public.profiles;
do $$ declare f record; begin
  for f in select p.oid::regprocedure s, has_function_privilege('authenticated',p.oid,'execute') a
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' loop
    execute format('revoke execute on function %s from public, anon', f.s);
    if f.a then execute format('grant execute on function %s to authenticated', f.s); end if;
    execute format('grant execute on function %s to service_role', f.s);
  end loop; end $$;
revoke execute on function public.resolve_login_email(text) from authenticated;
revoke execute on function public.enqueue_reengagement_pushes() from authenticated;

