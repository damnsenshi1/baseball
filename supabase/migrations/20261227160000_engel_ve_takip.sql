-- Takip isteği işlevi satır kurallarını atladığı için engellenen kişi yine takip edebiliyordu.
create or replace function public.guard_follow() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.blocked_between(coalesce(to_jsonb(new)->>'follower_id', to_jsonb(new)->>'requester_id')::uuid, coalesce(to_jsonb(new)->>'following_id', to_jsonb(new)->>'target_id')::uuid) then
    raise exception 'engelli' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.guard_follow() from public, anon, authenticated;
create trigger guard_follow before insert on public.follows for each row execute function public.guard_follow();
create trigger guard_follow_request before insert on public.follow_requests for each row execute function public.guard_follow();

-- Engelleyince bekleyen takip istekleri de silinir.
create or replace function public.after_block() returns trigger language plpgsql security definer set search_path = public as $$
begin
  delete from follows where (follower_id = new.blocker_id and following_id = new.blocked_id) or (follower_id = new.blocked_id and following_id = new.blocker_id);
  delete from follow_requests where (requester_id = new.blocker_id and target_id = new.blocked_id) or (requester_id = new.blocked_id and target_id = new.blocker_id);
  delete from notifications where user_id = new.blocker_id and actor_id = new.blocked_id;
  return new;
end $$;
delete from public.follows f using public.blocks b where (f.follower_id = b.blocker_id and f.following_id = b.blocked_id) or (f.follower_id = b.blocked_id and f.following_id = b.blocker_id);
delete from public.follow_requests r using public.blocks b where (r.requester_id = b.blocker_id and r.target_id = b.blocked_id) or (r.requester_id = b.blocked_id and r.target_id = b.blocker_id);
