-- 1) Topluluk üyeliği: kendini yönetici yapma ve özel topluluğa izinsiz girme kapalı.
create or replace function public.guard_community_member() returns trigger
language plpgsql set search_path = public as $$
declare v_open boolean; v_owner uuid;
begin
  -- Sunucu işlevleri (davet kabulü, istek onayı) kendi denetimini yapar.
  if current_user not in ('authenticated','anon') then return new; end if;
  select created_by, not coalesce(is_private,false) into v_owner, v_open from communities where id = new.community_id;
  if auth.uid() = v_owner then return new; end if;
  if tg_op = 'INSERT' then
    new.role := 'member';
    if not is_community_manager(new.community_id) then
      if new.user_id is distinct from auth.uid() then raise exception 'Yalnızca kendin katılabilirsin'; end if;
      new.status := case when coalesce(v_open,false) then 'active' else 'pending' end;
    end if;
    return new;
  end if;
  if old.user_id = v_owner or old.role = 'owner' then return old; end if;
  if not is_community_manager(new.community_id) then new.role := old.role; new.status := old.status; end if;
  if new.role = 'owner' then new.role := old.role; end if;
  new.user_id := old.user_id; new.community_id := old.community_id;
  return new;
end $$;
drop trigger if exists guard_community_member on public.community_members;
create trigger guard_community_member before insert or update on public.community_members for each row execute function public.guard_community_member();

-- Açık toplulukların üyeleri herkesçe görülebilir.
create or replace function public.community_is_open(p_community uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from communities where id = p_community and not coalesce(is_private,false) and not coalesce(is_hidden,false))
$$;
revoke all on function public.community_is_open(uuid) from public, anon;
grant execute on function public.community_is_open(uuid) to authenticated;
drop policy members_read on public.community_members;
create policy members_read on public.community_members for select to authenticated
  using (user_id = auth.uid() or community_is_open(community_id) or is_community_member(community_id) or is_community_manager(community_id));

create or replace function public.community_counts(p_ids uuid[]) returns table(community_id uuid, members bigint)
language sql stable security definer set search_path = public as $$
  select m.community_id, count(*) from community_members m join communities c on c.id = m.community_id
  where m.community_id = any(p_ids) and m.status = 'active' and (not coalesce(c.is_hidden,false) or is_community_member(c.id) or c.created_by = auth.uid())
  group by 1
$$;
revoke all on function public.community_counts(uuid[]) from public, anon;
grant execute on function public.community_counts(uuid[]) to authenticated;

-- 2) Bildirimi yalnızca sunucu yazar; kullanıcılar sahte bildirim gönderemez.
drop policy if exists "actor can create notification" on public.notifications;
drop policy if exists notification_actor_insert on public.notifications;
drop policy if exists notifications_insert_authenticated on public.notifications;
drop policy if exists baseball_final_notifications_insert on public.notifications;
create policy notifications_insert_staff on public.notifications for insert to authenticated with check (public.is_moderator());

create or replace function public.notify_meeting() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_owner uuid;
begin
  if tg_table_name = 'community_invites' then
    if new.status = 'pending' then perform _notify(new.invitee_id, new.inviter_id, 'community_invite', null, 'seni bir topluluğa davet etti'); end if;
  elsif tg_table_name = 'community_members' then
    if tg_op = 'INSERT' and new.status = 'pending' then
      select created_by into v_owner from communities where id = new.community_id;
      perform _notify(v_owner, new.user_id, 'community_request', null, 'topluluğuna katılmak istiyor');
    elsif tg_op = 'UPDATE' and old.status = 'pending' and new.status = 'active' and auth.uid() is distinct from new.user_id then
      perform _notify(new.user_id, auth.uid(), 'community_accept', null, 'topluluk isteğini kabul etti');
    end if;
  elsif tg_table_name = 'fan_match_actions' then
    if new.action = 'like' and exists(select 1 from fan_match_actions a where a.user_id = new.target_user_id and a.target_user_id = new.user_id and a.action = 'like') then
      perform _notify(new.target_user_id, new.user_id, 'fan_match', null, 'seninle eşleşti');
    end if;
  end if;
  return new;
end $$;
drop trigger if exists notify_community_invite on public.community_invites;
create trigger notify_community_invite after insert or update of status on public.community_invites for each row execute function public.notify_meeting();
drop trigger if exists notify_community_member on public.community_members;
create trigger notify_community_member after insert or update of status on public.community_members for each row execute function public.notify_meeting();
drop trigger if exists notify_fan_match on public.fan_match_actions;
create trigger notify_fan_match after insert or update of action on public.fan_match_actions for each row execute function public.notify_meeting();
revoke all on function public.notify_meeting() from public, anon, authenticated;

-- 3) Eşleşme: karşı tarafın beğenisi kullanıcıya görünmediği için sonucu sunucu hesaplar.
create or replace function public.fan_match_react(p_target uuid, p_like boolean) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_me uuid := auth.uid();
begin
  if v_me is null or p_target is null or p_target = v_me or blocked_between(v_me, p_target) then return false; end if;
  insert into fan_match_actions(user_id, target_user_id, action) values (v_me, p_target, case when p_like then 'like' else 'pass' end)
  on conflict (user_id, target_user_id) do update set action = excluded.action;
  if not p_like or not exists(select 1 from fan_match_actions where user_id = p_target and target_user_id = v_me and action = 'like') then return false; end if;
  insert into fan_matches(user_a, user_b) values (least(v_me,p_target), greatest(v_me,p_target)) on conflict do nothing;
  return true;
end $$;
revoke all on function public.fan_match_react(uuid,boolean) from public, anon;
grant execute on function public.fan_match_react(uuid,boolean) to authenticated;
do $$ declare r record; begin
  for r in select policyname from pg_policies where schemaname='public' and tablename='fan_matches' and cmd in ('INSERT','ALL') loop
    execute format('drop policy %I on public.fan_matches', r.policyname);
  end loop;
  if not exists(select 1 from pg_policies where schemaname='public' and tablename='fan_matches' and cmd='SELECT') then
    create policy fan_matches_read on public.fan_matches for select to authenticated using (auth.uid() in (user_a, user_b));
  end if;
end $$;

-- 4) Kurucu, moderatörler tarafından topluluktan çıkarılamaz.
create or replace function public.guard_community_owner() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated','anon') and old.role = 'owner' and old.user_id is distinct from auth.uid() then return null; end if;
  return old;
end $$;
drop trigger if exists guard_community_owner on public.community_members;
create trigger guard_community_owner before delete on public.community_members for each row execute function public.guard_community_owner();
