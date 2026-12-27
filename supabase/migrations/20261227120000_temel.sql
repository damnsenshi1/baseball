-- BASEBALL temel şema (eski projeden)
create extension if not exists pg_net with schema extensions;
set check_function_bodies = off;


CREATE FUNCTION public._push_type_enabled(p_user uuid, p_type text) RETURNS boolean
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  p public.push_notification_preferences%rowtype;
  t text := lower(coalesce(p_type,''));
begin
  select * into p from public.push_notification_preferences where user_id = p_user;
  if not found then return true; end if;
  if not p.all_enabled then return false; end if;

  -- following_post/following_reel generic "follow" kontrolünden önce gelmeli.
  if t in ('following_post','following_reel','followed_post') then return p.followed_posts; end if;
  if t in ('dm','message') or t like '%message%' then return p.messages; end if;
  if t like '%like%' then return p.likes; end if;
  if t like '%comment%' then return p.comments; end if;
  if t like '%follow%' then return p.follows; end if;
  if t = 'fan_match' then return true; end if;

  if t like '%opponent_goal%' then return p.matches and p.opponent_goal; end if;
  if t like '%goal%' then return p.matches and p.goal; end if;
  if t like '%red_card%' or t like '%redcard%' then return p.matches and p.red_card; end if;
  if t like '%halftime%' or t like '%half_time%' then return p.matches and p.halftime; end if;
  if t like '%match_starting%' or t like '%starting_soon%' then return p.matches and p.match_starting; end if;
  if t like '%match_started%' or t like '%kickoff%' then return p.matches and p.match_started; end if;
  if t like '%match_end%' or t like '%match_finished%' or t like '%final%' then return p.matches and p.match_end; end if;
  if t like '%match%' then return p.matches; end if;
  return true;
end;
$$;

CREATE FUNCTION public.accept_community_invite(p_invite uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v public.community_invites%rowtype; begin
 select * into v from public.community_invites where id=p_invite and invitee_id=auth.uid() and status='pending';
 if not found then raise exception 'Davet bulunamadı'; end if;
 insert into public.community_members(community_id,user_id,role,status) values(v.community_id,auth.uid(),'member','active')
 on conflict(community_id,user_id) do update set status='active';
 update public.community_invites set status='accepted' where id=p_invite;
end $$;

CREATE FUNCTION public.add_moderation_note(p_report_id uuid, p_target_user uuid, p_note text) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_id uuid; begin
  if not public.baseball_is_staff() then raise exception 'moderation_staff_required' using errcode='42501'; end if;
  if p_report_id is null or nullif(trim(coalesce(p_note,'')),'') is null then raise exception 'invalid_note'; end if;
  insert into public.moderation_notes(report_id,target_user_id,staff_id,note)
  values(p_report_id,p_target_user,auth.uid(),trim(p_note))
  returning id into v_id;
  begin
    insert into public.moderation_audit(staff_id,action,target_type,target_id,details)
    values(auth.uid(),'moderation_note','report',p_report_id,jsonb_build_object('note_id',v_id,'target_user',p_target_user));
  exception when others then null; end;
  return v_id;
end;
$$;

CREATE FUNCTION public.add_story_to_highlight(p_highlight_id uuid, p_story_id uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_pos integer; begin
  if not exists(select 1 from public.story_highlights where id=p_highlight_id and user_id=auth.uid()) then raise exception 'highlight_not_owned' using errcode='42501'; end if;
  if not exists(select 1 from public.stories where id=p_story_id and user_id=auth.uid()) then raise exception 'story_not_owned' using errcode='42501'; end if;
  select count(*)::integer into v_pos from public.story_highlight_items where highlight_id=p_highlight_id;
  if not exists(select 1 from public.story_highlight_items where highlight_id=p_highlight_id and story_id=p_story_id) then
    insert into public.story_highlight_items(highlight_id,story_id,position)
    values(p_highlight_id,p_story_id,v_pos);
  end if;
  return true;
end; $$;

CREATE FUNCTION public.announce_app_release_v24_4() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if new.is_active and new.notify_users then
    insert into public.notifications(user_id, actor_id, type, message, is_read)
    select p.id, p.id, 'app_update',
           'BASEBALL ' || new.version || ' güncellemesi hazır • ' || new.title,
           false
      from public.profiles p;
  end if;
  return new;
end;
$$;

CREATE FUNCTION public.app_update_healthcheck_v24_4() RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select jsonb_build_object(
    'ok', to_regclass('public.app_releases') is not null,
    'latest_build', coalesce((select max(build_number) from public.app_releases where is_active),0),
    'current_client_build', 50
  );
$$;

CREATE FUNCTION public.apply_user_sanction(p_user uuid, p_action text, p_reason text DEFAULT NULL::text, p_minutes integer DEFAULT NULL::integer) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_action text := lower(trim(coalesce(p_action,'')));
  v_reason text := nullif(trim(coalesce(p_reason,'')), '');
  v_id uuid;
  v_end timestamptz;
  v_active boolean;
  v_staff uuid := auth.uid();
  v_subject text;
  v_body text;
begin
  if not public.baseball_is_staff() then raise exception 'moderation_staff_required' using errcode='42501'; end if;
  if p_user is null or p_user = v_staff then raise exception 'invalid_sanction_target'; end if;
  if v_action not in ('warning','mute','suspend','ban') then raise exception 'invalid_sanction_action'; end if;
  if not exists(select 1 from public.profiles where id=p_user) then raise exception 'target_profile_not_found'; end if;

  v_reason := coalesce(v_reason, 'Topluluk kuralları ihlali');
  v_active := v_action <> 'warning';
  if v_action in ('mute','suspend') then
    v_end := now() + make_interval(mins => greatest(coalesce(p_minutes,1440),1));
  else
    v_end := null;
  end if;

  insert into public.user_sanctions(user_id,action,reason,active,issued_by,starts_at,ends_at)
  values(p_user,v_action,v_reason,v_active,v_staff,now(),v_end)
  returning id into v_id;

  begin
    insert into public.notifications(user_id,actor_id,type,message,is_read)
    values(
      p_user,
      v_staff,
      case when v_action='warning' then 'warning' else 'sanction' end,
      case
        when v_action='warning' then 'Moderasyon uyarısı: '||v_reason
        when v_action='mute' then 'Hesabın geçici olarak susturuldu. Sebep: '||v_reason
        when v_action='suspend' then 'Hesabın geçici olarak askıya alındı. Sebep: '||v_reason
        else 'Hesabın yasaklandı. Sebep: '||v_reason
      end,
      false
    );
  exception when others then null; end;

  v_subject := case v_action when 'warning' then 'Moderasyon uyarısı' when 'mute' then 'Hesap susturma işlemi' when 'suspend' then 'Hesap askıya alma işlemi' else 'Hesap yasaklama işlemi' end;
  v_body := v_subject||E'\nSebep: '||v_reason||
    case when v_end is null then '' else E'\nBitiş: '||v_end::text end||
    E'\nBu işlem hakkında Destek / İtiraz alanından yanıt verebilirsin.';
  begin
    insert into public.support_tickets(user_id,category,subject,body,status,last_message_at)
    values(p_user,'Moderasyon',v_subject,v_body,'waiting_user',now());
  exception when others then
    begin
      insert into public.support_tickets(user_id,category,subject,body,status)
      values(p_user,'Moderasyon',v_subject,v_body,'waiting_user');
    exception when others then null; end;
  end;

  begin
    insert into public.moderation_audit(staff_id,action,target_type,target_id,details)
    values(v_staff,'user_sanction','user',p_user,jsonb_build_object('action',v_action,'reason',v_reason,'minutes',p_minutes,'sanction_id',v_id));
  exception when others then null; end;

  return v_id;
end;
$$;

CREATE FUNCTION public.award_activity(activity text, event_key text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare vx int:=0; vb int:=0; inserted_count int:=0;
begin
 if auth.uid() is null then return; end if;
 if activity='post' then vx:=20; vb:=5;
 elsif activity='comment' then vx:=8; vb:=2;
 elsif activity='like' then vx:=2; vb:=0;
 elsif activity='quiz' then vx:=10; vb:=3;
 else return; end if;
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

CREATE FUNCTION public.award_founding_fan() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int;
begin
  perform pg_advisory_xact_lock(4611000);
  select coalesce(max(founder_number),0)+1 into n from public.founding_fans;
  if n <= 1000 then
    insert into public.founding_fans(user_id, founder_number)
    values(new.id, n) on conflict do nothing;
  end if;
  return new;
end;
$$;

CREATE FUNCTION public.baseball_can_manage_community(p_community uuid, p_user uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists(
    select 1 from public.communities c where c.id=p_community and c.created_by=p_user
  ) or exists(
    select 1 from public.community_members m
    where m.community_id=p_community and m.user_id=p_user
      and m.status='active' and m.role in ('owner','admin','moderator')
  );
$$;

CREATE FUNCTION public.baseball_enforce_write_sanction() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_uid uuid := auth.uid(); v_action text; begin
  if v_uid is null then return new; end if;
  select lower(action) into v_action
  from public.user_sanctions
  where user_id=v_uid and active=true and lower(action) in ('mute','suspend','ban')
    and (ends_at is null or ends_at > now())
  limit 1;
  if v_action is not null then raise exception 'account_write_restricted:%',v_action using errcode='42501'; end if;
  return new;
end; $$;

CREATE FUNCTION public.baseball_is_staff() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists(
    select 1 from public.profiles p
    where p.id = auth.uid()
      and coalesce(p.app_role,'user') in ('moderator','admin','owner')
  );
$$;

CREATE FUNCTION public.baseball_is_staff_v24_5() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists(
    select 1 from public.profiles p
    where p.id = auth.uid()
      and coalesce(p.app_role,'user') in ('moderator','admin','owner')
  );
$$;

CREATE FUNCTION public.baseball_social_notification() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare target uuid; actor uuid; pid uuid; kind text; msg text;
begin
 if tg_table_name='follows' then target:=new.following_id;actor:=new.follower_id;kind:='follow';msg:='seni takip etmeye başladı';
 elsif tg_table_name='post_likes' then select user_id into target from public.posts where id=new.post_id;actor:=new.user_id;pid:=new.post_id;kind:='like';msg:='gönderini beğendi';
 elsif tg_table_name='comments' then select user_id into target from public.posts where id=new.post_id;actor:=new.user_id;pid:=new.post_id;kind:='comment';msg:='gönderine yorum yaptı';
 elsif tg_table_name='direct_messages' then target:=new.receiver_id;actor:=new.sender_id;kind:='message';msg:='sana mesaj gönderdi';
 else return new; end if;
 if target is not null and actor is not null and target<>actor then insert into public.notifications(user_id,actor_id,type,post_id,message) values(target,actor,kind,pid,msg); end if;
 return new;
end $$;

CREATE FUNCTION public.baseball_story_expiry() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
  new.expires_at := coalesce(new.expires_at, coalesce(new.created_at, now()) + interval '24 hours');
  return new;
end $$;

CREATE FUNCTION public.bulk_delete_tickets(p_ids uuid[]) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_uid uuid := auth.uid();
  v_count integer := 0;
begin
  if v_uid is null then raise exception 'Oturum bulunamadı.'; end if;
  if not public.baseball_is_staff_v24_5() then raise exception 'Yetkisiz işlem.'; end if;

  insert into public.moderation_panel_tombstones(entity_type,entity_id,deleted_by)
  select 'ticket', id, v_uid from public.support_tickets where id = any(p_ids)
  on conflict(entity_type,entity_id) do update
    set deleted_by=excluded.deleted_by, deleted_at=now();
  get diagnostics v_count = row_count;

  begin
    update public.support_tickets set status='deleted',updated_at=now() where id=any(p_ids);
  exception when others then
    null;
  end;
  return v_count;
end;
$$;

CREATE FUNCTION public.bulk_ticket_status(p_ids uuid[], p_status text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ begin
 if not public.is_staff() then raise exception 'forbidden'; end if;
 update public.support_tickets set status=p_status,updated_at=now() where id=any(p_ids);
end $$;

create or replace function public.call_fcm_push() returns trigger language plpgsql security definer
set search_path to 'public','extensions','net' as $$
declare v_secret text;
begin
  select decrypted_secret into v_secret from vault.decrypted_secrets where name='push_webhook_secret';
  if v_secret is null then return new; end if;
  perform net.http_post(
    url := 'https://kzebtlzmpeqglnuevhbe.supabase.co/functions/v1/fcm-push',
    headers := jsonb_build_object('Content-Type','application/json','x-baseball-push-secret',v_secret),
    body := jsonb_build_object('type','INSERT','table','push_outbox','schema','public','record',to_jsonb(new),'old_record',null),
    timeout_milliseconds := 5000);
  return new;
exception when others then
  raise warning 'bildirim gönderilemedi: %', sqlerrm; -- bildirim hatası mesajı engellemesin
  return new;
end $$;

CREATE FUNCTION public.claim_mission_reward(mission_id text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare reward int; eligible boolean := false; n int := 0; gs record;
begin
  reward := case mission_id when 'daily_login' then 10 when 'daily_game' then 15 when 'daily_quiz' then 25 when 'weekly_games' then 75 when 'streak_3' then 40 when 'social_post' then 35 when 'social_like' then 20 when 'social_comment' then 25 when 'social_poll' then 20 when 'social_follow' then 20 when 'social_match' then 30 else 0 end;
  if reward=0 then raise exception 'Unknown mission'; end if;
  select * into gs from user_game_stats where user_id=auth.uid();
  if mission_id='daily_login' then eligible:=true;
  elsif mission_id='daily_game' then eligible:=coalesce(gs.games_played,0)>=1;
  elsif mission_id='daily_quiz' then eligible:=coalesce(gs.quiz_best,0)>=3;
  elsif mission_id='weekly_games' then eligible:=coalesce(gs.games_played,0)>=10;
  elsif mission_id='streak_3' then eligible:=coalesce(gs.streak,0)>=3;
  elsif mission_id='social_post' then select count(*) into n from posts where user_id=auth.uid() and created_at>=now()-interval '7 days'; eligible:=n>=3;
  elsif mission_id='social_like' then select count(*) into n from post_likes where user_id=auth.uid() and created_at>=now()-interval '7 days'; eligible:=n>=5;
  elsif mission_id='social_comment' then select count(*) into n from comments where user_id=auth.uid() and created_at>=now()-interval '7 days'; eligible:=n>=3;
  elsif mission_id='social_poll' then select count(*) into n from post_poll_votes where user_id=auth.uid() and created_at>=now()-interval '7 days'; eligible:=n>=2;
  elsif mission_id='social_follow' then select count(*) into n from follows where follower_id=auth.uid() and created_at>=now()-interval '7 days'; eligible:=n>=2;
  elsif mission_id='social_match' then select count(*) into n from fan_match_actions where user_id=auth.uid() and created_at>=now()-interval '7 days'; eligible:=n>=3;
  end if;
  if not eligible then raise exception 'Mission not completed'; end if;
  insert into mission_claims(user_id,mission_id) values(auth.uid(),mission_id);
  insert into user_game_stats(user_id,bp,xp) values(auth.uid(),reward,reward*2)
  on conflict(user_id) do update set bp=user_game_stats.bp+reward,xp=user_game_stats.xp+reward*2;
end $$;

CREATE FUNCTION public.clear_my_update_notifications() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n integer;
begin
  if auth.uid() is null then return 0; end if;
  delete from public.notifications
   where user_id = auth.uid()
     and type = 'app_update';
  get diagnostics n = row_count;
  return n;
end;
$$;

CREATE FUNCTION public.clear_own_dm_conversation(p_peer_id uuid) RETURNS timestamp with time zone
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_uid uuid := auth.uid();
  v_now timestamptz := now();
begin
  if v_uid is null then raise exception 'Oturum bulunamadı.'; end if;
  if p_peer_id is null or p_peer_id = v_uid then raise exception 'Geçersiz sohbet.'; end if;

  insert into public.dm_conversation_state(user_id,peer_id,cleared_at,updated_at)
  values (v_uid,p_peer_id,v_now,v_now)
  on conflict (user_id,peer_id) do update
    set cleared_at=excluded.cleared_at, updated_at=excluded.updated_at;

  update public.direct_messages
     set is_read=true
   where sender_id=p_peer_id and receiver_id=v_uid and is_read=false;

  return v_now;
end;
$$;

CREATE FUNCTION public.create_community_safe(p_name text, p_slug text, p_description text DEFAULT ''::text, p_sport text DEFAULT 'Genel'::text, p_is_private boolean DEFAULT false, p_is_hidden boolean DEFAULT false) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  insert into public.communities(name,slug,description,sport,created_by,is_private,is_hidden)
  values(trim(p_name),trim(p_slug),coalesce(p_description,''),coalesce(p_sport,'Genel'),auth.uid(),coalesce(p_is_private,false),coalesce(p_is_hidden,false))
  returning id into v_id;
  insert into public.community_members(community_id,user_id,role,status)
  values(v_id,auth.uid(),'owner','active')
  on conflict (community_id,user_id) do update set role='owner',status='active';
  return v_id;
end $$;

CREATE FUNCTION public.create_story_highlight(p_title text) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare v_id uuid; begin
  if auth.uid() is null then raise exception 'auth_required' using errcode='42501'; end if;
  insert into public.story_highlights(user_id,title)
  values(auth.uid(),left(coalesce(nullif(trim(p_title),''),'Öne Çıkanlar'),40))
  returning id into v_id;
  return v_id;
end; $$;

CREATE FUNCTION public.delete_moderation_report(p_report_id uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'Oturum bulunamadı.'; end if;
  if not public.baseball_is_staff_v24_5() then raise exception 'Yetkisiz işlem.'; end if;
  if p_report_id is null then return false; end if;

  insert into public.moderation_panel_tombstones(entity_type,entity_id,deleted_by)
  values ('report',p_report_id,v_uid)
  on conflict(entity_type,entity_id) do update
    set deleted_by=excluded.deleted_by, deleted_at=now();

  -- Physical delete is best-effort only. The tombstone above is the source of
  -- truth for the admin UI when legacy foreign keys keep the report alive.
  begin
    delete from public.reports where id=p_report_id;
  exception when others then
    null;
  end;
  return true;
end;
$$;

CREATE FUNCTION public.delete_my_account() RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ begin delete from auth.users where id=auth.uid(); end $$;

CREATE FUNCTION public.delete_own_direct_message(p_message_id uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_uid uuid := auth.uid();
  v_count integer := 0;
begin
  if v_uid is null then
    raise exception 'Oturum bulunamadı.';
  end if;

  delete from public.direct_messages
   where id = p_message_id
     and sender_id = v_uid;
  get diagnostics v_count = row_count;
  return v_count > 0;
end;
$$;

CREATE FUNCTION public.delete_story_highlight(p_highlight_id uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ begin
  if not exists(select 1 from public.story_highlights where id=p_highlight_id and user_id=auth.uid()) then raise exception 'highlight_not_owned' using errcode='42501'; end if;
  delete from public.story_highlight_items where highlight_id=p_highlight_id;
  delete from public.story_highlights where id=p_highlight_id and user_id=auth.uid();
  return true;
end; $$;

CREATE FUNCTION public.delete_support_ticket(p_ticket_id uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_uid uuid := auth.uid();
  v_owner uuid;
begin
  if v_uid is null then raise exception 'Oturum bulunamadı.'; end if;
  select user_id into v_owner from public.support_tickets where id=p_ticket_id;
  if v_owner is null then return true; end if;
  if v_owner <> v_uid and not public.baseball_is_staff_v24_5() then
    raise exception 'Yetkisiz işlem.';
  end if;

  insert into public.moderation_panel_tombstones(entity_type,entity_id,deleted_by)
  values ('ticket',p_ticket_id,v_uid)
  on conflict(entity_type,entity_id) do update
    set deleted_by=excluded.deleted_by, deleted_at=now();

  begin
    update public.support_tickets
       set status='deleted', updated_at=now()
     where id=p_ticket_id;
  exception when others then
    null;
  end;
  return true;
end;
$$;

CREATE FUNCTION public.edit_own_direct_message(p_message_id uuid, p_body text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_uid uuid := auth.uid();
  v_body text := trim(coalesce(p_body,''));
  v_count integer := 0;
begin
  if v_uid is null then raise exception 'Oturum bulunamadı.'; end if;
  if v_body = '' then raise exception 'Mesaj boş olamaz.'; end if;
  if length(v_body) > 4096 then raise exception 'Mesaj çok uzun.'; end if;

  update public.direct_messages
     set body=v_body
   where id=p_message_id and sender_id=v_uid;
  get diagnostics v_count = row_count;
  return v_count > 0;
end;
$$;

CREATE FUNCTION public.enqueue_direct_message_push() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  sender_name text := 'Yeni mesaj';
  push_body text := '';
begin
  if new.receiver_id is null or new.sender_id is null or new.receiver_id = new.sender_id then
    return new;
  end if;
  if coalesce(new.body::text,'') like '::react::%' then return new; end if;
  if coalesce(new.body::text,'') like '[QA NEWS DM %' then return new; end if;
  if coalesce(new.body::text,'') like '[BASEBALL_QA_%' then return new; end if;
  if coalesce(new.body::text,'') like 'QA-E2E-%' then return new; end if;
  if not public._push_type_enabled(new.receiver_id, 'dm') then return new; end if;

  select coalesce(nullif(trim(display_name),''), nullif(trim(username),''), 'Yeni mesaj')
    into sender_name
    from public.profiles where id = new.sender_id;

  push_body := coalesce(new.body::text, '');
  if push_body like '::reply::%' then
    push_body := regexp_replace(push_body, '^::reply::[^:]+::', '');
  end if;
  if trim(push_body) = '' then
    push_body := case
      when coalesce(new.media_type::text,'') = 'audio' then '🎙️ Sesli mesaj'
      when coalesce(new.media_type::text,'') = 'video' then '🎥 Video'
      when coalesce(new.media_url::text,'') <> '' then '📷 Fotoğraf'
      else 'Yeni mesaj'
    end;
  end if;
  push_body := left(push_body, 180);

  insert into public.push_outbox(user_id, source_table, source_id, title, body, data)
  values (
    new.receiver_id,
    'direct_messages',
    new.id::text,
    sender_name || ' • Yeni mesaj',
    push_body,
    jsonb_build_object(
      'type', 'dm',
      'message_id', new.id::text,
      'peer_id', new.sender_id::text,
      'route', '/messages/' || new.sender_id::text
    )
  ) on conflict (source_table, source_id, user_id) do nothing;

  return new;
end;
$$;

CREATE FUNCTION public.enqueue_notification_push() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  actor_name text := '';
  push_title text := 'BASEBALL';
  push_route text := '/notifications';
  push_body text := '';
  kind text := lower(coalesce(new.type::text,''));
  spoiler boolean := false;
begin
  if new.user_id is null then return new; end if;
  if new.actor_id = new.user_id and kind not in ('app_update','system') then return new; end if;
  if kind = 'dm' or kind = 'message' or kind like '%message%' then return new; end if;
  if not public._push_type_enabled(new.user_id, kind) then return new; end if;

  select coalesce(spoiler_mode,false) into spoiler
    from public.push_notification_preferences where user_id = new.user_id;
  spoiler := coalesce(spoiler,false);

  if new.actor_id is not null then
    select coalesce(nullif(trim(display_name),''), nullif(trim(username),''), '')
      into actor_name from public.profiles where id = new.actor_id;
  end if;

  if kind = 'app_update' then
    push_title := 'BASEBALL güncellemesi';
    push_route := '/settings';
  elsif kind in ('following_post','following_reel','followed_post') and new.post_id is not null then
    push_title := case when actor_name <> '' then actor_name || ' • BASEBALL' else 'BASEBALL' end;
    push_route := '/post/' || new.post_id::text;
  elsif kind like '%follow%' and new.actor_id is not null then
    push_title := case when actor_name <> '' then actor_name || ' • BASEBALL' else 'BASEBALL' end;
    push_route := '/user/' || new.actor_id::text;
  elsif new.post_id is not null then
    push_title := case when actor_name <> '' then actor_name || ' • BASEBALL' else 'BASEBALL' end;
    push_route := '/post/' || new.post_id::text;
  elsif kind = 'fan_match' then
    push_route := '/fan-match';
  elsif kind like '%match%' or kind like '%goal%' or kind like '%kickoff%' or kind like '%halftime%' or kind like '%red_card%' then
    push_route := '/live-scores';
  end if;

  push_body := coalesce(nullif(trim(new.message::text),''), 'Yeni bildirimin var.');
  if spoiler then
    if kind like '%opponent_goal%' then
      push_body := 'Favori takımının maçında rakip gol attı. Skor spoiler modu nedeniyle gizli.';
    elsif kind like '%goal%' then
      push_body := 'Favori takımının maçında gol var. Skor spoiler modu nedeniyle gizli.';
    elsif kind like '%match_end%' or kind like '%match_finished%' or kind like '%final%' then
      push_body := 'Favori takımının maçı bitti. Sonuç spoiler modu nedeniyle gizli.';
    elsif kind like '%match%' and push_body ~ '[0-9]+[[:space:]]*[-–:][[:space:]]*[0-9]+' then
      push_body := 'Favori takımınla ilgili yeni maç bildirimi var. Skor spoiler modu nedeniyle gizli.';
    end if;
  end if;

  if exists (
    select 1 from public.push_outbox o
     where o.user_id = new.user_id
       and lower(coalesce(o.data->>'type','')) = kind
       and o.body = push_body
       and coalesce(o.data->>'actor_id','') = coalesce(new.actor_id::text,'')
       and coalesce(o.data->>'post_id','') = coalesce(new.post_id::text,'')
       and o.created_at > now() - interval '90 seconds'
  ) then return new; end if;

  insert into public.push_outbox(user_id, source_table, source_id, title, body, data)
  values (
    new.user_id, 'notifications', new.id::text, push_title, left(push_body,220),
    jsonb_strip_nulls(jsonb_build_object(
      'type',kind,
      'notification_id',new.id::text,
      'actor_id',case when new.actor_id is null then null else new.actor_id::text end,
      'post_id',case when new.post_id is null then null else new.post_id::text end,
      'route',push_route
    ))
  ) on conflict (source_table, source_id, user_id) do nothing;
  return new;
end;
$$;

CREATE FUNCTION public.enqueue_reengagement_pushes() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare inserted_count int:=0;
begin
  -- Türkiye saatiyle gece bildirim yok.
  if extract(hour from (now() at time zone 'Europe/Istanbul')) not between 10 and 20 then
    return 0;
  end if;

  insert into public.push_outbox(user_id,source_table,source_id,title,body,data)
  select distinct on (t.user_id)
    t.user_id,
    'reengagement',
    t.user_id::text || ':' || to_char(current_date,'YYYYMMDD'),
    'Şef, tribün seni bekliyor 👀',
    'BASEBALL’da bugün neler olmuş bir bak. Sporun sosyal ağı sensiz eksik.',
    jsonb_build_object('type','reengagement','route','/home')
  from public.push_device_tokens t
  left join public.push_notification_preferences p on p.user_id=t.user_id
  where t.is_active=true
    and t.last_seen_at < now()-interval '36 hours'
    and coalesce(p.all_enabled,true)=true
    and not exists(
      select 1 from public.push_outbox o
      where o.user_id=t.user_id and o.source_table='reengagement'
        and o.created_at > now()-interval '24 hours'
    )
  order by t.user_id,t.last_seen_at desc
  on conflict(source_table,source_id,user_id) do nothing;
  get diagnostics inserted_count = row_count;
  return inserted_count;
end;
$$;

CREATE FUNCTION public.final_healthcheck_v24_5() RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select jsonb_build_object(
    'ok', true,
    'build', 50,
    'update_channel', to_regclass('public.app_releases') is not null,
    'dm_cutoff', to_regclass('public.dm_conversation_state') is not null,
    'moderation_tombstones', to_regclass('public.moderation_panel_tombstones') is not null,
    'report_withdraw_sync', to_regprocedure('public.withdraw_own_support_ticket(uuid)') is not null,
    'store_inventory', to_regclass('public.store_inventory_v24_2') is not null,
    'media_bucket_health', to_regprocedure('public.media_bucket_healthcheck_v24_3()') is not null,
    'fcm_tokens', to_regclass('public.push_device_tokens') is not null,
    'fcm_outbox', to_regclass('public.push_outbox') is not null
  );
$$;

CREATE FUNCTION public.handle_new_baseball_user() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  insert into public.profiles(id,username,display_name,onboarding_completed)
  values(new.id,
    lower(regexp_replace(coalesce(new.raw_user_meta_data->>'username','user_'||substr(new.id::text,1,8)),'[^a-zA-Z0-9_.]','','g')),
    coalesce(new.raw_user_meta_data->>'display_name',''),false)
  on conflict(id) do update set username=excluded.username,display_name=excluded.display_name;
  return new;
end $$;

CREATE FUNCTION public.handle_new_user() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
 insert into public.profiles(id,username,display_name) values(new.id,lower(coalesce(nullif(new.raw_user_meta_data->>'username',''),'user_'||substr(new.id::text,1,8))),coalesce(new.raw_user_meta_data->>'display_name','')) on conflict(id) do update set username=coalesce(nullif(excluded.username,''),profiles.username),display_name=coalesce(nullif(excluded.display_name,''),profiles.display_name);
 insert into public.user_game_stats(user_id) values(new.id) on conflict do nothing; return new;
end $$;

CREATE FUNCTION public.has_staff_role(uid uuid DEFAULT auth.uid()) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
 select coalesce((select app_role in ('moderator','admin','owner') from public.profiles where id=uid),false)
$$;

CREATE FUNCTION public.invite_post_collaborator(p_post_id uuid, p_user uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_owner uuid;
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'auth_required' using errcode='42501'; end if;
  select user_id into v_owner from public.posts where id=p_post_id;
  if v_owner is null then raise exception 'post_not_found'; end if;
  if v_owner <> v_uid then raise exception 'post_not_owned' using errcode='42501'; end if;
  if p_user is null or p_user=v_uid then raise exception 'invalid_collaborator'; end if;
  if not exists(select 1 from public.profiles where id=p_user) then raise exception 'collaborator_not_found'; end if;

  insert into public.post_collaborators(post_id,user_id,invited_by,status)
  values(p_post_id,p_user,v_uid,'pending')
  on conflict(post_id,user_id) do update set invited_by=excluded.invited_by,status='pending';

  begin
    insert into public.notifications(user_id,actor_id,type,post_id,message,is_read)
    values(p_user,v_uid,'collab_invite',p_post_id,'seni ortak gönderiye davet etti',false);
  exception when others then null; end;
  return true;
end;
$$;

CREATE FUNCTION public.is_admin(uid uuid DEFAULT auth.uid()) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
 select coalesce((select app_role in ('admin','owner') from public.profiles where id=uid),false)
$$;

CREATE FUNCTION public.is_community_manager(p_community uuid, p_user uuid DEFAULT auth.uid()) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
 select exists(select 1 from public.community_members m where m.community_id=p_community and m.user_id=p_user and m.status='active' and m.role in ('owner','admin','moderator'))
 or exists(select 1 from public.communities c where c.id=p_community and c.created_by=p_user);
$$;

CREATE FUNCTION public.is_community_member(p_community uuid, p_user uuid DEFAULT auth.uid()) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
 select exists(select 1 from public.community_members m where m.community_id=p_community and m.user_id=p_user and m.status='active');
$$;

CREATE FUNCTION public.is_community_staff(p_community uuid, p_user uuid DEFAULT auth.uid()) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
 select exists(select 1 from public.community_members m where m.community_id=p_community and m.user_id=p_user and m.status='active' and m.role in ('owner','admin','moderator'));
$$;

CREATE FUNCTION public.is_moderator(uid uuid DEFAULT auth.uid()) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select p.is_moderator from public.profiles p where p.id = uid), false)
$$;

CREATE FUNCTION public.is_owner(uid uuid DEFAULT auth.uid()) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
 select coalesce((select app_role='owner' from public.profiles where id=uid),false)
$$;

CREATE FUNCTION public.is_staff() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists(select 1 from public.profiles p where p.id=auth.uid() and coalesce(p.app_role,'user') in ('moderator','admin','owner'));
$$;

CREATE FUNCTION public.list_store_inventory_codes() RETURNS TABLE(item_code text)
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select i.item_code
  from public.store_inventory_v24_2 i
  where i.user_id = auth.uid()
  order by i.acquired_at desc;
$$;

CREATE FUNCTION public.mark_my_update_notifications_read() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n integer;
begin
  if auth.uid() is null then return 0; end if;
  update public.notifications
     set is_read = true
   where user_id = auth.uid()
     and type = 'app_update'
     and coalesce(is_read,false) = false;
  get diagnostics n = row_count;
  return n;
end;
$$;

CREATE FUNCTION public.media_bucket_healthcheck_v24_3() RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public', 'storage'
    AS $$
  select jsonb_build_object(
    'ok', b.id is not null,
    'bucket', b.id,
    'file_size_limit', b.file_size_limit,
    'allowed_mime_types', b.allowed_mime_types
  )
  from (select 1) seed
  left join storage.buckets b on b.id = 'post-media';
$$;

CREATE FUNCTION public.moderation_healthcheck() RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_role text := 'user';
  v_sanctions boolean := false;
  v_reports boolean := false;
begin
  select coalesce(app_role,'user') into v_role from public.profiles where id = auth.uid();
  if not public.baseball_is_staff() then
    return jsonb_build_object('ok',false,'role',v_role,'reason','staff_required');
  end if;
  select to_regclass('public.user_sanctions') is not null into v_sanctions;
  select to_regclass('public.reports') is not null into v_reports;
  return jsonb_build_object(
    'ok', true,
    'role', v_role,
    'sanctions_table', v_sanctions,
    'reports_table', v_reports,
    'remove_content', true,
    'apply_sanction', true,
    'revoke_sanction', true,
    'report_submit', true,
    'report_manage', true,
    'moderation_note', true,
    'mention_rpc', true,
    'story_views', true,
    'collaboration_rpc', true,
    'highlight_rpc', true
  );
end;
$$;

CREATE FUNCTION public.moderation_remove_content(p_target_type text, p_target_id uuid, p_report_id uuid DEFAULT NULL::uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_type text := lower(trim(coalesce(p_target_type,'')));
  v_owner uuid;
  v_changed integer := 0;
  v_staff uuid := auth.uid();
begin
  if not public.baseball_is_staff() then raise exception 'moderation_staff_required' using errcode='42501'; end if;
  if p_target_id is null then raise exception 'invalid_target'; end if;

  if v_type in ('post','reel') then
    update public.posts set is_hidden=true, updated_at=now() where id=p_target_id
    returning user_id into v_owner;
    get diagnostics v_changed = row_count;
  elsif v_type='story' then
    select user_id into v_owner from public.stories where id=p_target_id;
    delete from public.stories where id=p_target_id;
    get diagnostics v_changed = row_count;
  elsif v_type in ('comment','reply') then
    select user_id into v_owner from public.comments where id=p_target_id;
    delete from public.comments where id=p_target_id;
    get diagnostics v_changed = row_count;
  else
    raise exception 'unsupported_target_type:%', v_type;
  end if;

  if v_changed = 0 then raise exception 'moderation_target_not_changed'; end if;

  if v_owner is not null then
    begin
      insert into public.notifications(user_id,actor_id,type,message,is_read)
      values(v_owner,v_staff,'moderation','İçeriğin moderasyon tarafından kaldırıldı. Ayrıntılar için Destek / İtiraz alanını aç.',false);
    exception when others then null; end;
    begin
      insert into public.support_tickets(user_id,category,subject,body,status,last_message_at)
      values(v_owner,'Moderasyon','İçerik kaldırma işlemi','Bir içeriğin topluluk güvenliği kapsamında kaldırıldı.'||E'\nHedef: '||v_type||' • '||p_target_id::text||E'\nİtiraz etmek için bu talebe yanıt verebilirsin.','waiting_user',now());
    exception when others then null; end;
  end if;

  begin
    insert into public.moderation_audit(staff_id,action,target_type,target_id,details)
    values(v_staff,'content_removed',v_type,p_target_id,jsonb_build_object('report_id',p_report_id));
  exception when others then null; end;

  return true;
end;
$$;

CREATE FUNCTION public.moderation_set_report_status(p_report_id uuid, p_semantic text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare
  requested text := lower(trim(coalesce(p_semantic,'')));
  candidate text;
  candidates text[];
  actual text;
  has_updated boolean;
begin
  if not public.baseball_is_staff() then raise exception 'moderation_staff_required' using errcode='42501'; end if;
  if p_report_id is null then raise exception 'invalid_report_id'; end if;
  if not exists(select 1 from public.reports where id=p_report_id) then raise exception 'report_not_found'; end if;

  candidates := case requested
    when 'reviewing' then array['reviewing','in_review','open','pending']
    when 'resolved' then array['resolved','closed','accepted','actioned']
    when 'dismissed' then array['dismissed','rejected','no_violation','closed']
    when 'removed' then array['removed','resolved','actioned','closed']
    else array[requested]
  end;

  select exists(select 1 from information_schema.columns where table_schema='public' and table_name='reports' and column_name='updated_at') into has_updated;
  foreach candidate in array candidates loop
    begin
      if has_updated then
        execute 'update public.reports set status=$1,updated_at=now() where id=$2 returning status'
        into actual using candidate,p_report_id;
      else
        execute 'update public.reports set status=$1 where id=$2 returning status'
        into actual using candidate,p_report_id;
      end if;
      if actual is not null then
        begin
          insert into public.moderation_audit(staff_id,action,target_type,target_id,details)
          values(auth.uid(),'report_status','report',p_report_id,jsonb_build_object('requested',requested,'status',actual));
        exception when others then null; end;
        return actual;
      end if;
    exception when check_violation then null;
    end;
  end loop;
  raise exception 'reports_status_check_incompatible';
end;
$_$;

CREATE FUNCTION public.my_founding_fan() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(
    (select jsonb_build_object('founder',true,'number',founder_number,'season',season)
       from public.founding_fans where user_id=auth.uid()),
    jsonb_build_object('founder',false)
  );
$$;

CREATE FUNCTION public.my_referral_code() RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare c text;
begin
  if auth.uid() is null then return null; end if;
  select code into c from public.referral_codes where user_id=auth.uid();
  if c is null then
    c := upper(substr(replace(auth.uid()::text,'-',''),1,8));
    insert into public.referral_codes(user_id,code) values(auth.uid(),c)
    on conflict(user_id) do update set code=excluded.code
    returning code into c;
  end if;
  return c;
end;
$$;

CREATE FUNCTION public.notify_comment() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ declare owner uuid; begin select user_id into owner from public.posts where id=new.post_id; if owner is not null and owner<>new.user_id then insert into public.notifications(user_id,actor_id,type,post_id,message) values(owner,new.user_id,'comment',new.post_id,'gönderine yorum yaptı'); end if; return new; end $$;

CREATE FUNCTION public.notify_direct_message() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
 insert into public.notifications(user_id,actor_id,type,message,is_read,created_at)
 values(new.receiver_id,new.sender_id,'message','sana mesaj gönderdi',false,now());
 return new;
end $$;

CREATE FUNCTION public.notify_follow() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ begin insert into public.notifications(user_id,actor_id,type,message) values(new.following_id,new.follower_id,'follow','seni takip etmeye başladı'); return new; end $$;

CREATE FUNCTION public.notify_followers_on_new_post_r15() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  kind text;
  msg text;
begin
  if new.user_id is null then return new; end if;
  if coalesce(new.is_hidden,false) then return new; end if;
  if coalesce(new.visibility,'public') not in ('public','followers') then return new; end if;
  if new.scheduled_for is not null and new.scheduled_for > now() + interval '1 minute' then return new; end if;
  if coalesce(new.content,'') like '[BASEBALL_QA_%' or coalesce(new.content,'') like 'QA-E2E-%' then return new; end if;

  kind := case
    when lower(coalesce(new.topic,'')) = 'reels' then 'following_reel'
    else 'following_post'
  end;
  msg := case when kind='following_reel' then 'yeni bir Reels paylaştı' else 'yeni bir gönderi paylaştı' end;

  insert into public.notifications(user_id, actor_id, type, post_id, message, is_read)
  select f.follower_id, new.user_id, kind, new.id, msg, false
    from public.follows f
   where f.following_id = new.user_id
     and f.follower_id <> new.user_id
     and not exists (
       select 1 from public.notifications n
        where n.user_id=f.follower_id
          and n.actor_id=new.user_id
          and n.post_id=new.id
          and n.type=kind
     );
  return new;
end;
$$;

CREATE FUNCTION public.notify_like() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ declare owner uuid; begin select user_id into owner from public.posts where id=new.post_id; if owner is not null and owner<>new.user_id then insert into public.notifications(user_id,actor_id,type,post_id,message) values(owner,new.user_id,'like',new.post_id,'gönderini beğendi'); end if; return new; end $$;

CREATE FUNCTION public.purchase_store_item(item_id text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare price int;
begin
  price := case item_id when 'night_stand' then 80 when 'stadium_lights' then 120 when 'champ_frame' then 150 when 'fire_frame' then 100 when 'fb_theme' then 220 when 'gs_theme' then 220 when 'bjk_theme' then 220 when 'neon_card' then 180 when 'pulse_bg' then 140 when 'derby_badge' then 90 else 0 end;
  if price=0 then raise exception 'Unknown item'; end if;
  update user_game_stats set bp=bp-price where user_id=auth.uid() and bp>=price;
  if not found then raise exception 'Insufficient BP'; end if;
  insert into user_inventory(user_id,item_id) values(auth.uid(),item_id) on conflict do nothing;
end $$;

CREATE FUNCTION public.purchase_store_item_code(p_item_code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_uid uuid := auth.uid();
  v_code text := lower(trim(coalesce(p_item_code, '')));
  v_price integer;
  v_remaining integer;
  v_inserted text;
begin
  if v_uid is null then
    raise exception 'Oturum bulunamadı.';
  end if;

  v_price := case v_code
    when 'night_stand' then 0
    when 'stadium_lights' then 120
    when 'champ_frame' then 150
    when 'fire_frame' then 100
    when 'fb_theme' then 220
    when 'gs_theme' then 220
    when 'bjk_theme' then 220
    when 'neon_card' then 180
    when 'pulse_bg' then 0
    when 'derby_badge' then 90
    when 'fb_badge' then 95
    when 'gs_badge' then 95
    when 'bjk_badge' then 95
    when 'football_badge' then 70
    when 'basketball_badge' then 70
    when 'fb_frame' then 135
    when 'gs_frame' then 135
    when 'bjk_frame' then 135
    when 'basket_frame' then 120
    when 'card_striker_10' then 190
    when 'card_playmaker_8' then 160
    when 'card_keeper_1' then 145
    when 'card_guard_3' then 185
    when 'card_center_12' then 150
    else null
  end;

  if v_price is null then
    raise exception 'Bilinmeyen mağaza öğesi: %', v_code;
  end if;

  insert into public.user_game_stats(user_id)
  values (v_uid)
  on conflict (user_id) do nothing;

  -- Insert first makes double taps/concurrent requests idempotent. If the BP
  -- update below fails, PostgreSQL rolls back the whole function call.
  insert into public.store_inventory_v24_2(user_id, item_code)
  values (v_uid, v_code)
  on conflict (user_id, item_code) do nothing
  returning item_code into v_inserted;

  if v_inserted is null then
    select bp into v_remaining
    from public.user_game_stats
    where user_id = v_uid;

    return jsonb_build_object(
      'ok', true,
      'already_owned', true,
      'item_code', v_code,
      'bp', coalesce(v_remaining, 0)
    );
  end if;

  if v_price > 0 then
    update public.user_game_stats
       set bp = bp - v_price
     where user_id = v_uid
       and bp >= v_price
    returning bp into v_remaining;

    if not found then
      raise exception 'Yetersiz BP.';
    end if;
  else
    select bp into v_remaining
    from public.user_game_stats
    where user_id = v_uid;
  end if;

  return jsonb_build_object(
    'ok', true,
    'already_owned', false,
    'item_code', v_code,
    'price', v_price,
    'bp', coalesce(v_remaining, 0)
  );
end;
$$;

CREATE FUNCTION public.push_healthcheck() RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select jsonb_build_object(
    'tokens_table', to_regclass('public.push_device_tokens') is not null,
    'preferences_table', to_regclass('public.push_notification_preferences') is not null,
    'outbox_table', to_regclass('public.push_outbox') is not null,
    'active_tokens', case when auth.uid() is null then 0 else
      (select count(*) from public.push_device_tokens where user_id = auth.uid() and is_active) end,
    'pending_outbox', case when auth.uid() is null then 0 else
      (select count(*) from public.push_outbox where user_id = auth.uid() and sent_at is null) end
  );
$$;

CREATE FUNCTION public.qa_cleanup_artifacts(p_marker text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_uid uuid:=auth.uid();
  v_role text;
  v_count int:=0;
  v_ticket_ids uuid[];
begin
  if v_uid is null then return 0; end if;
  select coalesce(app_role,'user') into v_role from public.profiles where id=v_uid;
  if v_role not in ('owner','admin','moderator') then raise exception 'not_allowed'; end if;
  if p_marker is null or not (p_marker like 'QA-E2E-%' or p_marker like 'BASEBALL_QA_%') then raise exception 'invalid_marker'; end if;

  select coalesce(array_agg(id),'{}'::uuid[]) into v_ticket_ids
  from public.support_tickets
  where coalesce(subject,'') ilike '%'||p_marker||'%'
     or coalesce(body,'') ilike '%'||p_marker||'%'
     or report_id in (select id from public.reports where coalesce(reason,'')=p_marker or coalesce(details,'') ilike '%'||p_marker||'%');

  if array_length(v_ticket_ids,1) is not null then
    delete from public.support_ticket_messages where ticket_id=any(v_ticket_ids);
    delete from public.support_tickets where id=any(v_ticket_ids);
    get diagnostics v_count=row_count;
  end if;
  delete from public.reports where coalesce(reason,'')=p_marker or coalesce(details,'') ilike '%'||p_marker||'%';
  return v_count;
end;
$$;

CREATE FUNCTION public.record_game_result(game_name text, score_value integer) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare u uuid:=auth.uid(); today date:=current_date; old_date date; reward_xp int:=0; reward_bp int:=0;
begin if u is null then raise exception 'not authenticated'; end if; insert into public.user_game_stats(user_id) values(u) on conflict(user_id) do nothing; select last_active_date into old_date from public.user_game_stats where user_id=u;
 if game_name='quiz' then reward_xp:=greatest(score_value,0)*8; reward_bp:=case when score_value>=3 then 5 else 0 end; update public.user_game_stats set quiz_best=greatest(quiz_best,score_value) where user_id=u;
 elsif game_name='reaction' then reward_xp:=case when score_value between 1 and 249 then 20 when score_value between 250 and 349 then 12 else 6 end; reward_bp:=case when score_value between 1 and 299 then 3 else 1 end; update public.user_game_stats set best_reaction_ms=case when best_reaction_ms=0 then score_value else least(best_reaction_ms,score_value) end where user_id=u; end if;
 update public.user_game_stats set xp=xp+reward_xp,bp=bp+reward_bp,games_played=games_played+1,streak=case when old_date=today then streak when old_date=today-1 then streak+1 else 1 end,last_active_date=today,updated_at=now() where user_id=u;
end $$;

CREATE FUNCTION public.redeem_referral_code(p_code text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare inviter uuid; clean text:=upper(trim(coalesce(p_code,'')));
begin
  if auth.uid() is null or clean='' then return false; end if;
  select user_id into inviter from public.referral_codes where code=clean;
  if inviter is null or inviter=auth.uid() then return false; end if;
  insert into public.referrals(inviter_id,invitee_id,code)
  values(inviter,auth.uid(),clean) on conflict(invitee_id) do nothing;
  return found;
end;
$$;

CREATE FUNCTION public.register_push_token(p_token text, p_platform text DEFAULT 'android'::text, p_app_version text DEFAULT ''::text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if auth.uid() is null or coalesce(trim(p_token), '') = '' then
    return false;
  end if;

  insert into public.push_device_tokens(
    user_id, token, platform, app_version, is_active, updated_at, last_seen_at
  ) values (
    auth.uid(), trim(p_token), coalesce(nullif(trim(p_platform), ''), 'android'),
    coalesce(p_app_version, ''), true, now(), now()
  )
  on conflict (token) do update set
    user_id = auth.uid(),
    platform = excluded.platform,
    app_version = excluded.app_version,
    is_active = true,
    updated_at = now(),
    last_seen_at = now();

  return true;
end;
$$;

CREATE FUNCTION public.remove_story_from_highlight(p_highlight_id uuid, p_story_id uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ begin
  if not exists(select 1 from public.story_highlights where id=p_highlight_id and user_id=auth.uid()) then raise exception 'highlight_not_owned' using errcode='42501'; end if;
  delete from public.story_highlight_items where highlight_id=p_highlight_id and story_id=p_story_id;
  return true;
end; $$;

CREATE FUNCTION public.report_ticket_after_v10() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
 insert into public.support_tickets(user_id,category,subject,body,status,report_id,last_message_at)
 values(new.reporter_id,'Moderasyon','Şikâyet # '||left(new.id::text,8),new.reason||case when new.details<>'' then E'\n'||new.details else '' end,'waiting_staff',new.id,now());
 return new;
end $$;

CREATE FUNCTION public.report_to_ticket_v10() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare snap jsonb='{}'::jsonb; label text;
begin
 if new.target_type in ('post','reel') then select jsonb_build_object('content',content,'media_url',media_url,'user_id',user_id) into snap from public.posts where id::text=new.target_id;
 elsif new.target_type in ('comment','reply') then select jsonb_build_object('content',content,'media_url',media_url,'user_id',user_id,'post_id',post_id) into snap from public.comments where id::text=new.target_id;
 elsif new.target_type='story' then select jsonb_build_object('caption',caption,'media_url',media_url,'user_id',user_id) into snap from public.stories where id::text=new.target_id;
 elsif new.target_type in ('user','profile') then select jsonb_build_object('display_name',display_name,'username',username,'bio',bio,'avatar_url',avatar_url) into snap from public.profiles where id::text=new.target_id;
 end if;
 new.target_snapshot=coalesce(snap,'{}'::jsonb);
 return new;
end $$;

CREATE FUNCTION public.request_follow_v10(p_target uuid) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare approval boolean;
begin
 if auth.uid() is null or auth.uid()=p_target then return 'none'; end if;
 select follow_approval_required into approval from public.profiles where id=p_target;
 if coalesce(approval,false)=false then
   insert into public.follows(follower_id,following_id) values(auth.uid(),p_target) on conflict do nothing;
   delete from public.follow_requests where requester_id=auth.uid() and target_id=p_target;
   return 'following';
 end if;
 delete from public.follow_requests where requester_id=auth.uid() and target_id=p_target;
 insert into public.follow_requests(requester_id,target_id,status) values(auth.uid(),p_target,'pending');
 return 'requested';
end $$;

CREATE FUNCTION public.resolve_follow_request(p_request_id bigint, p_accept boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  r public.follow_requests%rowtype;
begin
  select * into r
  from public.follow_requests
  where id = p_request_id
  for update;

  if not found then
    raise exception 'Takip isteği bulunamadı';
  end if;
  if r.target_id <> auth.uid() then
    raise exception 'Bu isteği çözme yetkin yok';
  end if;
  if r.status <> 'pending' then
    return;
  end if;

  if p_accept then
    insert into public.follows(follower_id, following_id)
    values (r.requester_id, r.target_id)
    on conflict do nothing;

    delete from public.notifications
    where user_id = r.target_id
      and actor_id = r.requester_id
      and type = 'follow_request';

    begin
      if not exists (
        select 1 from public.notifications n
        where n.user_id = r.requester_id
          and n.actor_id = r.target_id
          and n.type = 'follow_accepted'
          and n.created_at > now() - interval '10 minutes'
      ) then
        insert into public.notifications(user_id, actor_id, type, message, is_read)
        values (r.requester_id, r.target_id, 'follow_accepted', 'takip isteğini kabul etti', false);
      end if;
    exception
      when unique_violation then null;
      when others then
        raise warning 'follow_accepted notification skipped: %', sqlerrm;
    end;
  else
    delete from public.notifications
    where user_id = r.target_id
      and actor_id = r.requester_id
      and type = 'follow_request';
  end if;

  delete from public.follow_requests where id = p_request_id;
end;
$$;

CREATE FUNCTION public.resolve_follow_request_by_user(p_requester uuid, p_accept boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  r public.follow_requests%rowtype;
begin
  select * into r
  from public.follow_requests
  where requester_id = p_requester
    and target_id = auth.uid()
    and status = 'pending'
  order by created_at desc
  limit 1
  for update;

  if not found then
    raise exception 'Bekleyen takip isteği bulunamadı';
  end if;

  if p_accept then
    -- Relationship first. Repeated taps are harmless.
    insert into public.follows(follower_id, following_id)
    values (r.requester_id, r.target_id)
    on conflict do nothing;

    -- Remove the actionable request notification from the target account.
    delete from public.notifications
    where user_id = r.target_id
      and actor_id = r.requester_id
      and type = 'follow_request';

    -- Acceptance notification is secondary; never fail the follow transaction.
    begin
      if not exists (
        select 1
        from public.notifications n
        where n.user_id = r.requester_id
          and n.actor_id = r.target_id
          and n.type = 'follow_accepted'
          and n.created_at > now() - interval '10 minutes'
      ) then
        insert into public.notifications(user_id, actor_id, type, message, is_read)
        values (
          r.requester_id,
          r.target_id,
          'follow_accepted',
          'takip isteğini kabul etti',
          false
        );
      end if;
    exception
      when unique_violation then null;
      when others then
        raise warning 'follow_accepted notification skipped: %', sqlerrm;
    end;
  else
    delete from public.notifications
    where user_id = r.target_id
      and actor_id = r.requester_id
      and type = 'follow_request';
  end if;

  -- Remove all copies of this pending request after accept/reject.
  delete from public.follow_requests
  where requester_id = r.requester_id
    and target_id = r.target_id;
end;
$$;

CREATE FUNCTION public.resolve_login_email(p_username text) RETURNS text
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public', 'auth'
    AS $$
  select u.email
  from public.profiles p
  join auth.users u on u.id = p.id
  where lower(p.username) = lower(trim(leading '@' from p_username))
  limit 1;
$$;

CREATE FUNCTION public.resolve_post_collaboration(p_post_id uuid, p_accept boolean) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_uid uuid := auth.uid();
  v_inviter uuid;
  v_status text := case when p_accept then 'accepted' else 'declined' end;
begin
  if v_uid is null then raise exception 'auth_required' using errcode='42501'; end if;
  select invited_by into v_inviter from public.post_collaborators where post_id=p_post_id and user_id=v_uid for update;
  if v_inviter is null then raise exception 'collaboration_invite_not_found'; end if;
  update public.post_collaborators set status=v_status where post_id=p_post_id and user_id=v_uid;
  begin
    insert into public.notifications(user_id,actor_id,type,post_id,message,is_read)
    values(v_inviter,v_uid,case when p_accept then 'collab_accept' else 'collab_decline' end,p_post_id,case when p_accept then 'ortak gönderi davetini kabul etti' else 'ortak gönderi davetini reddetti' end,false);
  exception when others then null; end;
  return v_status;
end;
$$;

CREATE FUNCTION public.revoke_user_sanctions(p_user uuid) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_count integer := 0;
  v_staff uuid := auth.uid();
begin
  if not public.baseball_is_staff() then raise exception 'moderation_staff_required' using errcode='42501'; end if;
  if p_user is null then raise exception 'invalid_target'; end if;
  update public.user_sanctions set active=false where user_id=p_user and active=true;
  get diagnostics v_count = row_count;
  begin
    insert into public.notifications(user_id,actor_id,type,message,is_read)
    values(p_user,v_staff,'moderation','Hesabındaki aktif moderasyon kısıtlaması kaldırıldı.',false);
  exception when others then null; end;
  begin
    insert into public.moderation_audit(staff_id,action,target_type,target_id,details)
    values(v_staff,'sanctions_revoked','user',p_user,jsonb_build_object('count',v_count));
  exception when others then null; end;
  return v_count;
end;
$$;

CREATE FUNCTION public.send_mention_notifications(p_usernames text[], p_type text DEFAULT 'mention'::text, p_post_id uuid DEFAULT NULL::uuid, p_message text DEFAULT 'senden bahsetti'::text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_actor uuid := auth.uid();
  v_count integer := 0;
  v_target uuid;
  v_name text;
  v_type text := lower(trim(coalesce(p_type,'mention')));
begin
  if v_actor is null then raise exception 'auth_required' using errcode='42501'; end if;
  if p_usernames is null or cardinality(p_usernames)=0 then return 0; end if;
  if v_type not in ('mention','post_mention','comment_mention','story_mention','reel_mention') then
    v_type := 'mention';
  end if;

  foreach v_name in array p_usernames loop
    select id into v_target
    from public.profiles
    where lower(username)=lower(trim(leading '@' from coalesce(v_name,'')))
    limit 1;
    if v_target is null or v_target=v_actor then
      v_target := null;
      continue;
    end if;
    begin
      insert into public.notifications(user_id,actor_id,type,post_id,message,is_read)
      values(v_target,v_actor,v_type,p_post_id,left(coalesce(nullif(trim(p_message),''),'senden bahsetti'),500),false);
      v_count := v_count+1;
    exception when unique_violation then null;
    end;
    v_target := null;
  end loop;
  return v_count;
end;
$$;

CREATE FUNCTION public.set_app_role(p_user uuid, p_role text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
 if not public.is_owner() then raise exception 'Only owner can change staff roles'; end if;
 if p_role not in ('user','moderator','admin') then raise exception 'Invalid role'; end if;
 update public.profiles set app_role=p_role,is_moderator=(p_role in ('moderator','admin')) where id=p_user and app_role<>'owner';
end $$;

CREATE FUNCTION public.set_push_followed_post_notifications(p_enabled boolean) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if auth.uid() is null then return false; end if;
  insert into public.push_notification_preferences(user_id, followed_posts, updated_at)
  values(auth.uid(), coalesce(p_enabled,true), now())
  on conflict (user_id) do update set
    followed_posts = excluded.followed_posts,
    updated_at = now();
  return true;
end;
$$;

CREATE FUNCTION public.set_push_notification_preferences(p_all_enabled boolean, p_messages boolean, p_likes boolean, p_comments boolean, p_follows boolean, p_matches boolean) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if auth.uid() is null then return false; end if;
  insert into public.push_notification_preferences(
    user_id, all_enabled, messages, likes, comments, follows, matches, updated_at
  ) values (
    auth.uid(), coalesce(p_all_enabled,true), coalesce(p_messages,true),
    coalesce(p_likes,true), coalesce(p_comments,true), coalesce(p_follows,true),
    coalesce(p_matches,true), now()
  )
  on conflict (user_id) do update set
    all_enabled = excluded.all_enabled,
    messages = excluded.messages,
    likes = excluded.likes,
    comments = excluded.comments,
    follows = excluded.follows,
    matches = excluded.matches,
    updated_at = now();
  return true;
end;
$$;

CREATE FUNCTION public.set_updated_at() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public'
    AS $$
begin
  new.updated_at = now();
  return new;
end;
$$;

CREATE FUNCTION public.store_healthcheck_v24_2() RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select jsonb_build_object(
    'ok', true,
    'rpc', 'purchase_store_item_code',
    'inventory', 'store_inventory_v24_2',
    'inventory_item_type', (
      select data_type
      from information_schema.columns
      where table_schema = 'public'
        and table_name = 'store_inventory_v24_2'
        and column_name = 'item_code'
      limit 1
    )
  );
$$;

CREATE FUNCTION public.store_healthcheck_v24_4() RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select jsonb_build_object(
    'ok', true,
    'catalog_version', '24.4',
    'purchase_rpc', 'purchase_store_item_code',
    'inventory', 'store_inventory_v24_2',
    'team_badge_column', exists(
      select 1 from information_schema.columns
      where table_schema='public' and table_name='profiles' and column_name='team_badge'
    ),
    'featured_card_column', exists(
      select 1 from information_schema.columns
      where table_schema='public' and table_name='profiles' and column_name='featured_player_card'
    )
  );
$$;

CREATE FUNCTION public.submit_content_report(p_target_type text, p_target_id uuid, p_reason text, p_details text DEFAULT ''::text, p_snapshot jsonb DEFAULT '{}'::jsonb) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_type text := lower(trim(coalesce(p_target_type,'content')));
  v_reason text := left(coalesce(nullif(trim(p_reason),''),'Diğer'),120);
  has_details boolean;
  has_snapshot boolean;
  has_status boolean;
  status_default text;
  status_nullable text;
  candidate text;
begin
  if v_uid is null then raise exception 'auth_required' using errcode='42501'; end if;
  if p_target_id is null then raise exception 'invalid_report_target'; end if;
  if to_regclass('public.reports') is null then raise exception 'reports_table_missing'; end if;
  if v_type not in ('post','reel','story','comment','reply','user','profile','content') then
    v_type := 'content';
  end if;

  select exists(select 1 from information_schema.columns where table_schema='public' and table_name='reports' and column_name='details') into has_details;
  select exists(select 1 from information_schema.columns where table_schema='public' and table_name='reports' and column_name='target_snapshot') into has_snapshot;
  select exists(select 1 from information_schema.columns where table_schema='public' and table_name='reports' and column_name='status') into has_status;
  if has_status then
    select column_default,is_nullable into status_default,status_nullable
    from information_schema.columns
    where table_schema='public' and table_name='reports' and column_name='status';
  end if;

  -- First let the database use its own status DEFAULT where possible.
  begin
    if has_details and has_snapshot then
      execute 'insert into public.reports(reporter_id,target_type,target_id,reason,details,target_snapshot) values($1,$2,$3,$4,$5,$6) returning id'
      into v_id using v_uid,v_type,p_target_id,v_reason,coalesce(p_details,''),coalesce(p_snapshot,'{}'::jsonb);
    elsif has_details then
      execute 'insert into public.reports(reporter_id,target_type,target_id,reason,details) values($1,$2,$3,$4,$5) returning id'
      into v_id using v_uid,v_type,p_target_id,v_reason,coalesce(p_details,'');
    else
      execute 'insert into public.reports(reporter_id,target_type,target_id,reason) values($1,$2,$3,$4) returning id'
      into v_id using v_uid,v_type,p_target_id,v_reason;
    end if;
    return v_id;
  exception
    when not_null_violation or check_violation then
      -- Legacy installations may require an explicit status with a different
      -- CHECK vocabulary. Try common semantic equivalents.
      null;
  end;

  if not has_status then
    raise exception 'report_insert_failed_without_status_column';
  end if;

  foreach candidate in array array['open','pending','new','reviewing','in_review'] loop
    begin
      if has_details and has_snapshot then
        execute 'insert into public.reports(reporter_id,target_type,target_id,reason,details,target_snapshot,status) values($1,$2,$3,$4,$5,$6,$7) returning id'
        into v_id using v_uid,v_type,p_target_id,v_reason,coalesce(p_details,''),coalesce(p_snapshot,'{}'::jsonb),candidate;
      elsif has_details then
        execute 'insert into public.reports(reporter_id,target_type,target_id,reason,details,status) values($1,$2,$3,$4,$5,$6) returning id'
        into v_id using v_uid,v_type,p_target_id,v_reason,coalesce(p_details,''),candidate;
      else
        execute 'insert into public.reports(reporter_id,target_type,target_id,reason,status) values($1,$2,$3,$4,$5) returning id'
        into v_id using v_uid,v_type,p_target_id,v_reason,candidate;
      end if;
      return v_id;
    exception
      when check_violation or not_null_violation then null;
    end;
  end loop;

  raise exception 'reports_status_check_incompatible';
end;
$_$;

CREATE FUNCTION public.unregister_push_token(p_token text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if auth.uid() is null then return false; end if;
  update public.push_device_tokens
     set is_active = false, updated_at = now()
   where token = p_token and user_id = auth.uid();
  return true;
end;
$$;

CREATE FUNCTION public.v23_is_close_friend(p_owner uuid, p_viewer uuid DEFAULT auth.uid()) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
 select p_owner=p_viewer or exists(select 1 from public.close_friends c where c.owner_id=p_owner and c.friend_id=p_viewer);
$$;

CREATE FUNCTION public.v23_is_following(p_owner uuid, p_viewer uuid DEFAULT auth.uid()) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
 select p_owner=p_viewer or exists(select 1 from public.follows f where f.follower_id=p_viewer and f.following_id=p_owner);
$$;

CREATE FUNCTION public.v23_is_moderator(p_user uuid DEFAULT auth.uid()) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
 select exists(select 1 from public.profiles p where p.id=p_user and coalesce(p.app_role,'user') in ('moderator','admin','owner'));
$$;

CREATE FUNCTION public.withdraw_own_support_ticket(p_ticket_id uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_uid uuid := auth.uid();
  v_owner uuid;
  v_report_id uuid;
begin
  if v_uid is null then raise exception 'Oturum bulunamadı.'; end if;
  if p_ticket_id is null then return false; end if;

  select user_id, report_id
    into v_owner, v_report_id
    from public.support_tickets
   where id = p_ticket_id;

  if v_owner is null then return true; end if;
  if v_owner <> v_uid then raise exception 'Yalnız kendi talebini geri çekebilirsin.'; end if;

  -- New schemas store the visible state as withdrawn. Legacy CHECK constraints
  -- may reject it; in that case closed is used and the tombstone remains the
  -- authoritative source for both user/admin UI.
  begin
    update public.support_tickets
       set status = 'withdrawn', updated_at = now()
     where id = p_ticket_id and user_id = v_uid;
  exception when check_violation then
    begin
      update public.support_tickets
         set status = 'closed', updated_at = now()
       where id = p_ticket_id and user_id = v_uid;
    exception when others then
      null;
    end;
  end;

  insert into public.moderation_panel_tombstones(entity_type,entity_id,deleted_by)
  values ('ticket',p_ticket_id,v_uid)
  on conflict(entity_type,entity_id) do update
    set deleted_by=excluded.deleted_by, deleted_at=now();

  if v_report_id is not null then
    begin
      update public.reports
         set status='withdrawn'
       where id=v_report_id and reporter_id=v_uid;
    exception when others then
      null;
    end;

    insert into public.moderation_panel_tombstones(entity_type,entity_id,deleted_by)
    values ('report',v_report_id,v_uid)
    on conflict(entity_type,entity_id) do update
      set deleted_by=excluded.deleted_by, deleted_at=now();
  end if;

  return true;
end;
$$;

CREATE TABLE public.app_releases (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    version text NOT NULL,
    build_number integer NOT NULL,
    title text DEFAULT 'Yeni BASEBALL güncellemesi'::text NOT NULL,
    message text DEFAULT 'Yeni sürüm hazır.'::text NOT NULL,
    mandatory boolean DEFAULT false NOT NULL,
    android_url text DEFAULT ''::text NOT NULL,
    ios_url text DEFAULT ''::text NOT NULL,
    web_url text DEFAULT ''::text NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    notify_users boolean DEFAULT true NOT NULL,
    published_at timestamp with time zone DEFAULT now() NOT NULL,
    sha256 text,
    file_size_bytes bigint,
    minimum_supported_build integer DEFAULT 0 NOT NULL
);

CREATE TABLE public.blocks (
    blocker_id uuid NOT NULL,
    blocked_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT blocks_check CHECK ((blocker_id <> blocked_id))
);

CREATE TABLE public.close_friends (
    owner_id uuid NOT NULL,
    friend_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.collection_items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    collection_id uuid NOT NULL,
    user_id uuid NOT NULL,
    item_type text NOT NULL,
    item_id text NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT collection_items_item_type_v24_2_check CHECK ((item_type = ANY (ARRAY['post'::text, 'reel'::text, 'news'::text, 'culture'::text, 'match'::text])))
);

CREATE TABLE public.comment_likes (
    comment_id uuid NOT NULL,
    user_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.comments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    post_id uuid NOT NULL,
    user_id uuid NOT NULL,
    content text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    media_url text,
    parent_id uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    media_type text DEFAULT 'text'::text NOT NULL,
    CONSTRAINT comments_content_check CHECK (((char_length(content) >= 1) AND (char_length(content) <= 1000)))
);

CREATE TABLE public.communities (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    slug text NOT NULL,
    description text,
    sport text,
    team text,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now(),
    is_hidden boolean DEFAULT false NOT NULL,
    is_private boolean DEFAULT false NOT NULL,
    avatar_url text,
    cover_url text
);

CREATE TABLE public.community_invites (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    community_id uuid NOT NULL,
    inviter_id uuid NOT NULL,
    invitee_id uuid NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT community_invites_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'declined'::text, 'cancelled'::text])))
);

CREATE TABLE public.community_members (
    community_id uuid NOT NULL,
    user_id uuid NOT NULL,
    role text DEFAULT 'member'::text,
    created_at timestamp with time zone DEFAULT now(),
    status text DEFAULT 'active'::text
);

CREATE TABLE public.community_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    community_id uuid NOT NULL,
    user_id uuid NOT NULL,
    body text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    reply_to uuid,
    edited_at timestamp with time zone,
    CONSTRAINT community_messages_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 2000)))
);

CREATE TABLE public.content_collections (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    name text NOT NULL,
    icon text DEFAULT 'bookmark'::text,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.content_drafts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    kind text NOT NULL,
    payload jsonb DEFAULT '{}'::jsonb,
    scheduled_for timestamp with time zone,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.content_reports (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    reporter_id uuid,
    target_type text NOT NULL,
    target_id text NOT NULL,
    reason text NOT NULL,
    status text DEFAULT 'open'::text,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.conversation_preferences (
    user_id uuid NOT NULL,
    other_user_id uuid NOT NULL,
    is_archived boolean DEFAULT false,
    is_muted boolean DEFAULT false,
    is_pinned boolean DEFAULT false,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.culture_user_state (
    user_id uuid NOT NULL,
    item_key text NOT NULL,
    saved boolean DEFAULT false,
    status text DEFAULT 'plan'::text,
    rating integer,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.daily_missions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code text,
    title text NOT NULL,
    description text,
    xp integer DEFAULT 0,
    bp integer DEFAULT 0,
    active boolean DEFAULT true
);

CREATE TABLE public.daily_tasks (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code text NOT NULL,
    title text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    target integer DEFAULT 1 NOT NULL,
    xp_reward integer DEFAULT 0 NOT NULL,
    bp_reward integer DEFAULT 0 NOT NULL,
    cadence text DEFAULT 'daily'::text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    CONSTRAINT daily_tasks_cadence_check CHECK ((cadence = ANY (ARRAY['daily'::text, 'weekly'::text])))
);

CREATE TABLE public.direct_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    sender_id uuid NOT NULL,
    receiver_id uuid NOT NULL,
    body text NOT NULL,
    is_read boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    media_url text,
    reply_to_id bigint,
    deleted_at timestamp with time zone,
    media_type text DEFAULT 'text'::text NOT NULL,
    duration_ms integer,
    CONSTRAINT direct_messages_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 2000))),
    CONSTRAINT direct_messages_check CHECK ((sender_id <> receiver_id))
);

CREATE TABLE public.dm_conversation_state (
    user_id uuid NOT NULL,
    peer_id uuid NOT NULL,
    cleared_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.fan_match_actions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    target_user_id uuid NOT NULL,
    action text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT fan_match_actions_action_check CHECK ((action = ANY (ARRAY['like'::text, 'pass'::text]))),
    CONSTRAINT fan_match_actions_check CHECK ((user_id <> target_user_id))
);

CREATE TABLE public.fan_matches (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_a uuid NOT NULL,
    user_b uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT fan_matches_check CHECK ((user_a <> user_b))
);

CREATE TABLE public.favorite_leagues (
    user_id uuid NOT NULL,
    league text NOT NULL
);

CREATE TABLE public.favorite_teams (
    user_id uuid NOT NULL,
    team text NOT NULL
);

CREATE TABLE public.follow_requests (
    id bigint NOT NULL,
    requester_id uuid NOT NULL,
    target_id uuid NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT follow_requests_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'rejected'::text])))
);

ALTER TABLE public.follow_requests ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.follow_requests_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.followed_entities (
    user_id uuid NOT NULL,
    entity_type text NOT NULL,
    entity_key text NOT NULL,
    label text NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.follows (
    follower_id uuid NOT NULL,
    following_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT follows_check CHECK ((follower_id <> following_id))
);

CREATE TABLE public.founding_fans (
    user_id uuid NOT NULL,
    founder_number integer NOT NULL,
    season text DEFAULT 'Season One'::text NOT NULL,
    awarded_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT founding_fans_founder_number_check CHECK (((founder_number >= 1) AND (founder_number <= 1000)))
);

CREATE TABLE public.game_events (
    user_id uuid NOT NULL,
    event_key text NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.hidden_posts (
    user_id uuid NOT NULL,
    post_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.match_room_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    room_id uuid,
    user_id uuid,
    body text NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.match_rooms (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    external_match_id text NOT NULL,
    sport text NOT NULL,
    title text,
    status text DEFAULT 'scheduled'::text,
    starts_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.message_reactions (
    id bigint NOT NULL,
    message_id uuid NOT NULL,
    user_id uuid,
    emoji text NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);

ALTER TABLE public.message_reactions ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.message_reactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.mission_claims (
    user_id uuid NOT NULL,
    mission_id text NOT NULL,
    claim_day date DEFAULT CURRENT_DATE NOT NULL,
    claimed_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.moderation_audit (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    staff_id uuid,
    action text NOT NULL,
    target_type text,
    target_id text,
    details jsonb DEFAULT '{}'::jsonb,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.moderation_notes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    report_id uuid,
    target_user_id uuid,
    staff_id uuid,
    note text NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.moderation_panel_tombstones (
    entity_type text NOT NULL,
    entity_id uuid NOT NULL,
    deleted_by uuid NOT NULL,
    deleted_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT moderation_panel_tombstones_entity_type_check CHECK ((entity_type = ANY (ARRAY['report'::text, 'ticket'::text])))
);

CREATE TABLE public.music_tracks (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    title text NOT NULL,
    artist text DEFAULT 'BASEBALL Audio'::text,
    audio_url text NOT NULL,
    cover_url text,
    duration_seconds integer,
    provider text DEFAULT 'baseball'::text,
    license_label text DEFAULT 'royalty-free / licensed'::text,
    active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.notification_preferences (
    user_id uuid NOT NULL,
    messages boolean DEFAULT true,
    reactions boolean DEFAULT true,
    follows boolean DEFAULT true,
    comments boolean DEFAULT true,
    matches boolean DEFAULT true,
    games boolean DEFAULT true,
    sound boolean DEFAULT true,
    vibration boolean DEFAULT true,
    quiet_hours jsonb DEFAULT '{}'::jsonb,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.notifications (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    actor_id uuid,
    type text NOT NULL,
    post_id uuid,
    message text DEFAULT ''::text,
    is_read boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.post_bookmarks (
    user_id uuid NOT NULL,
    post_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.post_collaborators (
    post_id uuid NOT NULL,
    user_id uuid NOT NULL,
    invited_by uuid NOT NULL,
    status text DEFAULT 'pending'::text,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.post_likes (
    post_id uuid NOT NULL,
    user_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.post_locations (
    post_id uuid NOT NULL,
    label text,
    city text,
    country text,
    latitude double precision,
    longitude double precision,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.post_mentions (
    post_id uuid NOT NULL,
    user_id uuid NOT NULL,
    mentioned_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.post_poll_votes (
    post_id uuid NOT NULL,
    user_id uuid NOT NULL,
    option_index integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT post_poll_votes_option_index_check CHECK (((option_index >= 0) AND (option_index <= 5)))
);

CREATE TABLE public.post_polls (
    post_id uuid NOT NULL,
    question text NOT NULL,
    options jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT post_polls_question_check CHECK (((char_length(question) >= 1) AND (char_length(question) <= 180)))
);

CREATE TABLE public.post_reposts (
    id bigint NOT NULL,
    post_id uuid NOT NULL,
    user_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.post_reposts ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.post_reposts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.post_tags (
    post_id uuid NOT NULL,
    tag text NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.posts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    content text NOT NULL,
    sport text,
    media_url text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    topic text DEFAULT 'Tartışma'::text NOT NULL,
    is_hidden boolean DEFAULT false NOT NULL,
    visibility text DEFAULT 'public'::text NOT NULL,
    allow_comments boolean DEFAULT true NOT NULL,
    location_label text,
    media_type text DEFAULT 'auto'::text,
    audio_url text,
    audio_title text,
    audio_artist text,
    cover_url text,
    scheduled_for timestamp with time zone,
    published_at timestamp with time zone DEFAULT now(),
    CONSTRAINT posts_content_check CHECK (((char_length(content) >= 1) AND (char_length(content) <= 2000))),
    CONSTRAINT posts_visibility_check CHECK ((visibility = ANY (ARRAY['public'::text, 'followers'::text, 'close_friends'::text, 'only_me'::text])))
);

CREATE TABLE public.profile_pins (
    user_id uuid NOT NULL,
    post_id uuid NOT NULL,
    "position" integer DEFAULT 0,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.profiles (
    id uuid NOT NULL,
    username text,
    display_name text DEFAULT 'BASEBALL Taraftarı'::text NOT NULL,
    bio text DEFAULT 'Sporun olduğu her yerde.'::text NOT NULL,
    avatar_url text,
    cover_url text,
    country text,
    xp integer DEFAULT 0 NOT NULL,
    bp integer DEFAULT 0 NOT NULL,
    level integer DEFAULT 1 NOT NULL,
    streak integer DEFAULT 0 NOT NULL,
    prediction_accuracy double precision DEFAULT 0 NOT NULL,
    profile_theme text DEFAULT 'baseball'::text NOT NULL,
    avatar_frame text DEFAULT 'default'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    onboarding_completed boolean DEFAULT false NOT NULL,
    is_private boolean DEFAULT false NOT NULL,
    dm_policy text DEFAULT 'everyone'::text NOT NULL,
    is_moderator boolean DEFAULT false NOT NULL,
    follow_approval_required boolean DEFAULT false NOT NULL,
    app_role text DEFAULT 'user'::text NOT NULL,
    team_badge text DEFAULT ''::text NOT NULL,
    featured_player_card text DEFAULT ''::text NOT NULL,
    CONSTRAINT profiles_app_role_check CHECK ((app_role = ANY (ARRAY['user'::text, 'moderator'::text, 'admin'::text, 'owner'::text]))),
    CONSTRAINT profiles_bp_check CHECK ((bp >= 0)),
    CONSTRAINT profiles_level_check CHECK ((level >= 1)),
    CONSTRAINT profiles_prediction_accuracy_check CHECK (((prediction_accuracy >= (0)::double precision) AND (prediction_accuracy <= (100)::double precision))),
    CONSTRAINT profiles_streak_check CHECK ((streak >= 0)),
    CONSTRAINT profiles_xp_check CHECK ((xp >= 0))
);

CREATE TABLE public.push_device_tokens (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    token text NOT NULL,
    platform text DEFAULT 'android'::text NOT NULL,
    app_version text DEFAULT ''::text NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    last_seen_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.push_notification_preferences (
    user_id uuid NOT NULL,
    all_enabled boolean DEFAULT true NOT NULL,
    messages boolean DEFAULT true NOT NULL,
    likes boolean DEFAULT true NOT NULL,
    comments boolean DEFAULT true NOT NULL,
    follows boolean DEFAULT true NOT NULL,
    matches boolean DEFAULT true NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    followed_posts boolean DEFAULT true NOT NULL,
    match_starting boolean DEFAULT true NOT NULL,
    match_started boolean DEFAULT true NOT NULL,
    goal boolean DEFAULT true NOT NULL,
    opponent_goal boolean DEFAULT true NOT NULL,
    halftime boolean DEFAULT true NOT NULL,
    red_card boolean DEFAULT true NOT NULL,
    match_end boolean DEFAULT true NOT NULL,
    spoiler_mode boolean DEFAULT false NOT NULL
);

CREATE TABLE public.push_outbox (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    source_table text NOT NULL,
    source_id text NOT NULL,
    title text NOT NULL,
    body text NOT NULL,
    data jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    sent_at timestamp with time zone,
    error text
);

CREATE TABLE public.reels (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid,
    video_url text NOT NULL,
    caption text,
    location_label text,
    sport text,
    team text,
    league text,
    match_external_id text,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.referral_codes (
    user_id uuid NOT NULL,
    code text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.referrals (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    inviter_id uuid NOT NULL,
    invitee_id uuid NOT NULL,
    code text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT referrals_check CHECK ((inviter_id <> invitee_id))
);

CREATE TABLE public.reports (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    reporter_id uuid NOT NULL,
    target_type text NOT NULL,
    target_id text NOT NULL,
    reason text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'open'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    details text DEFAULT ''::text NOT NULL,
    evidence_url text,
    target_snapshot jsonb DEFAULT '{}'::jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    assigned_to uuid,
    CONSTRAINT reports_status_check CHECK ((status = ANY (ARRAY['open'::text, 'reviewing'::text, 'resolved'::text, 'rejected'::text]))),
    CONSTRAINT reports_target_type_check CHECK ((target_type = ANY (ARRAY['post'::text, 'comment'::text, 'user'::text])))
);

CREATE TABLE public.reward_ledger (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid,
    source text NOT NULL,
    xp integer DEFAULT 0,
    bp integer DEFAULT 0,
    meta jsonb DEFAULT '{}'::jsonb,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.saved_drafts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid,
    draft_type text NOT NULL,
    payload jsonb DEFAULT '{}'::jsonb,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.store_inventory_v24_2 (
    user_id uuid NOT NULL,
    item_code text NOT NULL,
    acquired_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.store_items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    category text NOT NULL,
    price_bp integer DEFAULT 0 NOT NULL,
    asset_value text DEFAULT ''::text NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE public.stories (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid,
    media_url text NOT NULL,
    caption text,
    visibility text DEFAULT 'followers'::text,
    location_label text,
    match_external_id text,
    created_at timestamp with time zone DEFAULT now(),
    expires_at timestamp with time zone DEFAULT (now() + '24:00:00'::interval),
    music_label text,
    media_type text DEFAULT 'image'::text NOT NULL,
    duration_ms integer,
    audio_url text,
    audio_title text,
    editor_overlays jsonb DEFAULT '[]'::jsonb NOT NULL,
    media_scale double precision DEFAULT 1 NOT NULL,
    media_x double precision DEFAULT 0 NOT NULL,
    media_y double precision DEFAULT 0 NOT NULL,
    CONSTRAINT stories_media_scale_check CHECK (((media_scale >= (0.25)::double precision) AND (media_scale <= (4.5)::double precision))),
    CONSTRAINT stories_media_x_check CHECK (((media_x >= ('-1'::integer)::double precision) AND (media_x <= (1)::double precision))),
    CONSTRAINT stories_media_y_check CHECK (((media_y >= ('-1'::integer)::double precision) AND (media_y <= (1)::double precision)))
);

CREATE TABLE public.story_highlight_items (
    highlight_id uuid NOT NULL,
    story_id uuid NOT NULL,
    "position" integer DEFAULT 0,
    added_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.story_highlights (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    title text NOT NULL,
    cover_url text,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.story_mutes (
    user_id uuid NOT NULL,
    muted_user_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT story_mutes_check CHECK ((user_id <> muted_user_id))
);

CREATE TABLE public.story_views (
    story_id uuid NOT NULL,
    viewer_id uuid NOT NULL,
    viewed_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.support_ticket_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    ticket_id uuid NOT NULL,
    sender_id uuid NOT NULL,
    body text NOT NULL,
    attachment_url text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.support_tickets (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid,
    category text NOT NULL,
    subject text NOT NULL,
    body text NOT NULL,
    status text DEFAULT 'open'::text,
    attachment_url text,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now(),
    report_id uuid,
    priority text DEFAULT 'normal'::text NOT NULL,
    assigned_to uuid,
    last_message_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.task_progress (
    user_id uuid NOT NULL,
    task_id uuid NOT NULL,
    period_key text NOT NULL,
    progress integer DEFAULT 0 NOT NULL,
    claimed boolean DEFAULT false NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.user_achievements (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid,
    code text NOT NULL,
    title text NOT NULL,
    description text,
    earned_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.user_activity_rewards (
    user_id uuid NOT NULL,
    event_key text NOT NULL,
    activity text NOT NULL,
    xp_awarded integer DEFAULT 0 NOT NULL,
    bp_awarded integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.user_appearance_settings (
    user_id uuid NOT NULL,
    theme_pack text DEFAULT 'baseball'::text,
    accent text DEFAULT 'purple'::text,
    background_style text DEFAULT 'gradient'::text,
    card_style text DEFAULT 'glass'::text,
    density text DEFAULT 'comfortable'::text,
    reduce_motion boolean DEFAULT false,
    sync_across_devices boolean DEFAULT true,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.user_blocks (
    blocker_id uuid NOT NULL,
    blocked_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT user_blocks_check CHECK ((blocker_id <> blocked_id))
);

CREATE TABLE public.user_favorite_leagues (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    external_league_id text,
    league_name text,
    sport text,
    logo_url text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    league text
);

ALTER TABLE public.user_favorite_leagues ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.user_favorite_leagues_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.user_favorite_teams (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    external_team_id text,
    team_name text,
    sport text,
    league_name text,
    logo_url text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    team text
);

ALTER TABLE public.user_favorite_teams ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.user_favorite_teams_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.user_game_stats (
    user_id uuid NOT NULL,
    xp integer DEFAULT 0 NOT NULL,
    bp integer DEFAULT 0 NOT NULL,
    streak integer DEFAULT 0 NOT NULL,
    profile_theme text DEFAULT 'Mor Gece'::text NOT NULL,
    avatar_frame text DEFAULT 'Klasik'::text NOT NULL,
    last_active_date date,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    best_reaction_ms integer DEFAULT 0 NOT NULL,
    quiz_best integer DEFAULT 0 NOT NULL,
    games_played integer DEFAULT 0 NOT NULL,
    team_badge text DEFAULT ''::text NOT NULL,
    featured_player_card text DEFAULT ''::text NOT NULL,
    CONSTRAINT user_game_stats_bp_check CHECK ((bp >= 0)),
    CONSTRAINT user_game_stats_streak_check CHECK ((streak >= 0)),
    CONSTRAINT user_game_stats_xp_check CHECK ((xp >= 0))
);

CREATE TABLE public.user_interests (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    sport text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.user_interests ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.user_interests_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.user_inventory (
    user_id uuid NOT NULL,
    item_id uuid NOT NULL,
    purchased_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.user_locations (
    user_id uuid NOT NULL,
    city text,
    country text,
    latitude double precision,
    longitude double precision,
    "precision" text DEFAULT 'approximate'::text,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.user_mission_progress (
    user_id uuid NOT NULL,
    mission_id uuid NOT NULL,
    progress integer DEFAULT 0,
    completed boolean DEFAULT false,
    day date DEFAULT CURRENT_DATE NOT NULL
);

CREATE TABLE public.user_mutes (
    user_id uuid NOT NULL,
    target_user_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    owner_id uuid,
    muted_user_id uuid
);

CREATE TABLE public.user_presence (
    user_id uuid NOT NULL,
    last_seen timestamp with time zone DEFAULT now(),
    is_online boolean DEFAULT false,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.user_privacy_settings (
    user_id uuid NOT NULL,
    show_last_seen text DEFAULT 'following'::text,
    show_online boolean DEFAULT true,
    read_receipts boolean DEFAULT true,
    allow_messages text DEFAULT 'everyone'::text,
    allow_mentions text DEFAULT 'everyone'::text,
    location_match boolean DEFAULT false,
    show_approx_location boolean DEFAULT false,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.user_sanctions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    action text NOT NULL,
    reason text NOT NULL,
    starts_at timestamp with time zone DEFAULT now() NOT NULL,
    ends_at timestamp with time zone,
    active boolean DEFAULT true NOT NULL,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    issued_by uuid,
    CONSTRAINT user_sanctions_action_check CHECK ((action = ANY (ARRAY['warning'::text, 'mute'::text, 'suspend'::text, 'ban'::text])))
);

GRANT ALL ON FUNCTION public._push_type_enabled(p_user uuid, p_type text) TO anon;
GRANT ALL ON FUNCTION public._push_type_enabled(p_user uuid, p_type text) TO authenticated;
GRANT ALL ON FUNCTION public._push_type_enabled(p_user uuid, p_type text) TO service_role;

GRANT ALL ON FUNCTION public.accept_community_invite(p_invite uuid) TO anon;
GRANT ALL ON FUNCTION public.accept_community_invite(p_invite uuid) TO authenticated;
GRANT ALL ON FUNCTION public.accept_community_invite(p_invite uuid) TO service_role;

GRANT ALL ON FUNCTION public.add_moderation_note(p_report_id uuid, p_target_user uuid, p_note text) TO anon;
GRANT ALL ON FUNCTION public.add_moderation_note(p_report_id uuid, p_target_user uuid, p_note text) TO authenticated;
GRANT ALL ON FUNCTION public.add_moderation_note(p_report_id uuid, p_target_user uuid, p_note text) TO service_role;

GRANT ALL ON FUNCTION public.add_story_to_highlight(p_highlight_id uuid, p_story_id uuid) TO anon;
GRANT ALL ON FUNCTION public.add_story_to_highlight(p_highlight_id uuid, p_story_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.add_story_to_highlight(p_highlight_id uuid, p_story_id uuid) TO service_role;

GRANT ALL ON FUNCTION public.announce_app_release_v24_4() TO anon;
GRANT ALL ON FUNCTION public.announce_app_release_v24_4() TO authenticated;
GRANT ALL ON FUNCTION public.announce_app_release_v24_4() TO service_role;

REVOKE ALL ON FUNCTION public.app_update_healthcheck_v24_4() FROM PUBLIC;
GRANT ALL ON FUNCTION public.app_update_healthcheck_v24_4() TO anon;
GRANT ALL ON FUNCTION public.app_update_healthcheck_v24_4() TO authenticated;
GRANT ALL ON FUNCTION public.app_update_healthcheck_v24_4() TO service_role;

GRANT ALL ON FUNCTION public.apply_user_sanction(p_user uuid, p_action text, p_reason text, p_minutes integer) TO anon;
GRANT ALL ON FUNCTION public.apply_user_sanction(p_user uuid, p_action text, p_reason text, p_minutes integer) TO authenticated;
GRANT ALL ON FUNCTION public.apply_user_sanction(p_user uuid, p_action text, p_reason text, p_minutes integer) TO service_role;

REVOKE ALL ON FUNCTION public.award_activity(activity text, event_key text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.award_activity(activity text, event_key text) TO anon;
GRANT ALL ON FUNCTION public.award_activity(activity text, event_key text) TO authenticated;
GRANT ALL ON FUNCTION public.award_activity(activity text, event_key text) TO service_role;

GRANT ALL ON FUNCTION public.award_founding_fan() TO anon;
GRANT ALL ON FUNCTION public.award_founding_fan() TO authenticated;
GRANT ALL ON FUNCTION public.award_founding_fan() TO service_role;

REVOKE ALL ON FUNCTION public.baseball_can_manage_community(p_community uuid, p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.baseball_can_manage_community(p_community uuid, p_user uuid) TO anon;
GRANT ALL ON FUNCTION public.baseball_can_manage_community(p_community uuid, p_user uuid) TO authenticated;
GRANT ALL ON FUNCTION public.baseball_can_manage_community(p_community uuid, p_user uuid) TO service_role;

GRANT ALL ON FUNCTION public.baseball_enforce_write_sanction() TO anon;
GRANT ALL ON FUNCTION public.baseball_enforce_write_sanction() TO authenticated;
GRANT ALL ON FUNCTION public.baseball_enforce_write_sanction() TO service_role;

GRANT ALL ON FUNCTION public.baseball_is_staff() TO anon;
GRANT ALL ON FUNCTION public.baseball_is_staff() TO authenticated;
GRANT ALL ON FUNCTION public.baseball_is_staff() TO service_role;

REVOKE ALL ON FUNCTION public.baseball_is_staff_v24_5() FROM PUBLIC;
GRANT ALL ON FUNCTION public.baseball_is_staff_v24_5() TO anon;
GRANT ALL ON FUNCTION public.baseball_is_staff_v24_5() TO authenticated;
GRANT ALL ON FUNCTION public.baseball_is_staff_v24_5() TO service_role;

GRANT ALL ON FUNCTION public.baseball_social_notification() TO anon;
GRANT ALL ON FUNCTION public.baseball_social_notification() TO authenticated;
GRANT ALL ON FUNCTION public.baseball_social_notification() TO service_role;

GRANT ALL ON FUNCTION public.baseball_story_expiry() TO anon;
GRANT ALL ON FUNCTION public.baseball_story_expiry() TO authenticated;
GRANT ALL ON FUNCTION public.baseball_story_expiry() TO service_role;

REVOKE ALL ON FUNCTION public.bulk_delete_tickets(p_ids uuid[]) FROM PUBLIC;
GRANT ALL ON FUNCTION public.bulk_delete_tickets(p_ids uuid[]) TO anon;
GRANT ALL ON FUNCTION public.bulk_delete_tickets(p_ids uuid[]) TO authenticated;
GRANT ALL ON FUNCTION public.bulk_delete_tickets(p_ids uuid[]) TO service_role;

GRANT ALL ON FUNCTION public.bulk_ticket_status(p_ids uuid[], p_status text) TO anon;
GRANT ALL ON FUNCTION public.bulk_ticket_status(p_ids uuid[], p_status text) TO authenticated;
GRANT ALL ON FUNCTION public.bulk_ticket_status(p_ids uuid[], p_status text) TO service_role;

GRANT ALL ON FUNCTION public.call_fcm_push() TO anon;
GRANT ALL ON FUNCTION public.call_fcm_push() TO authenticated;
GRANT ALL ON FUNCTION public.call_fcm_push() TO service_role;

GRANT ALL ON FUNCTION public.claim_mission_reward(mission_id text) TO anon;
GRANT ALL ON FUNCTION public.claim_mission_reward(mission_id text) TO authenticated;
GRANT ALL ON FUNCTION public.claim_mission_reward(mission_id text) TO service_role;

GRANT ALL ON FUNCTION public.clear_my_update_notifications() TO anon;
GRANT ALL ON FUNCTION public.clear_my_update_notifications() TO authenticated;
GRANT ALL ON FUNCTION public.clear_my_update_notifications() TO service_role;

REVOKE ALL ON FUNCTION public.clear_own_dm_conversation(p_peer_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.clear_own_dm_conversation(p_peer_id uuid) TO anon;
GRANT ALL ON FUNCTION public.clear_own_dm_conversation(p_peer_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.clear_own_dm_conversation(p_peer_id uuid) TO service_role;

GRANT ALL ON FUNCTION public.create_community_safe(p_name text, p_slug text, p_description text, p_sport text, p_is_private boolean, p_is_hidden boolean) TO anon;
GRANT ALL ON FUNCTION public.create_community_safe(p_name text, p_slug text, p_description text, p_sport text, p_is_private boolean, p_is_hidden boolean) TO authenticated;
GRANT ALL ON FUNCTION public.create_community_safe(p_name text, p_slug text, p_description text, p_sport text, p_is_private boolean, p_is_hidden boolean) TO service_role;

GRANT ALL ON FUNCTION public.create_story_highlight(p_title text) TO anon;
GRANT ALL ON FUNCTION public.create_story_highlight(p_title text) TO authenticated;
GRANT ALL ON FUNCTION public.create_story_highlight(p_title text) TO service_role;

REVOKE ALL ON FUNCTION public.delete_moderation_report(p_report_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.delete_moderation_report(p_report_id uuid) TO anon;
GRANT ALL ON FUNCTION public.delete_moderation_report(p_report_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.delete_moderation_report(p_report_id uuid) TO service_role;

REVOKE ALL ON FUNCTION public.delete_my_account() FROM PUBLIC;
GRANT ALL ON FUNCTION public.delete_my_account() TO anon;
GRANT ALL ON FUNCTION public.delete_my_account() TO authenticated;
GRANT ALL ON FUNCTION public.delete_my_account() TO service_role;

REVOKE ALL ON FUNCTION public.delete_own_direct_message(p_message_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.delete_own_direct_message(p_message_id uuid) TO anon;
GRANT ALL ON FUNCTION public.delete_own_direct_message(p_message_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.delete_own_direct_message(p_message_id uuid) TO service_role;

GRANT ALL ON FUNCTION public.delete_story_highlight(p_highlight_id uuid) TO anon;
GRANT ALL ON FUNCTION public.delete_story_highlight(p_highlight_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.delete_story_highlight(p_highlight_id uuid) TO service_role;

REVOKE ALL ON FUNCTION public.delete_support_ticket(p_ticket_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.delete_support_ticket(p_ticket_id uuid) TO anon;
GRANT ALL ON FUNCTION public.delete_support_ticket(p_ticket_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.delete_support_ticket(p_ticket_id uuid) TO service_role;

REVOKE ALL ON FUNCTION public.edit_own_direct_message(p_message_id uuid, p_body text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.edit_own_direct_message(p_message_id uuid, p_body text) TO anon;
GRANT ALL ON FUNCTION public.edit_own_direct_message(p_message_id uuid, p_body text) TO authenticated;
GRANT ALL ON FUNCTION public.edit_own_direct_message(p_message_id uuid, p_body text) TO service_role;

GRANT ALL ON FUNCTION public.enqueue_direct_message_push() TO anon;
GRANT ALL ON FUNCTION public.enqueue_direct_message_push() TO authenticated;
GRANT ALL ON FUNCTION public.enqueue_direct_message_push() TO service_role;

GRANT ALL ON FUNCTION public.enqueue_notification_push() TO anon;
GRANT ALL ON FUNCTION public.enqueue_notification_push() TO authenticated;
GRANT ALL ON FUNCTION public.enqueue_notification_push() TO service_role;

GRANT ALL ON FUNCTION public.enqueue_reengagement_pushes() TO anon;
GRANT ALL ON FUNCTION public.enqueue_reengagement_pushes() TO authenticated;
GRANT ALL ON FUNCTION public.enqueue_reengagement_pushes() TO service_role;

REVOKE ALL ON FUNCTION public.final_healthcheck_v24_5() FROM PUBLIC;
GRANT ALL ON FUNCTION public.final_healthcheck_v24_5() TO anon;
GRANT ALL ON FUNCTION public.final_healthcheck_v24_5() TO authenticated;
GRANT ALL ON FUNCTION public.final_healthcheck_v24_5() TO service_role;

GRANT ALL ON FUNCTION public.handle_new_baseball_user() TO anon;
GRANT ALL ON FUNCTION public.handle_new_baseball_user() TO authenticated;
GRANT ALL ON FUNCTION public.handle_new_baseball_user() TO service_role;

GRANT ALL ON FUNCTION public.handle_new_user() TO anon;
GRANT ALL ON FUNCTION public.handle_new_user() TO authenticated;
GRANT ALL ON FUNCTION public.handle_new_user() TO service_role;

GRANT ALL ON FUNCTION public.has_staff_role(uid uuid) TO anon;
GRANT ALL ON FUNCTION public.has_staff_role(uid uuid) TO authenticated;
GRANT ALL ON FUNCTION public.has_staff_role(uid uuid) TO service_role;

GRANT ALL ON FUNCTION public.invite_post_collaborator(p_post_id uuid, p_user uuid) TO anon;
GRANT ALL ON FUNCTION public.invite_post_collaborator(p_post_id uuid, p_user uuid) TO authenticated;
GRANT ALL ON FUNCTION public.invite_post_collaborator(p_post_id uuid, p_user uuid) TO service_role;

GRANT ALL ON FUNCTION public.is_admin(uid uuid) TO anon;
GRANT ALL ON FUNCTION public.is_admin(uid uuid) TO authenticated;
GRANT ALL ON FUNCTION public.is_admin(uid uuid) TO service_role;

GRANT ALL ON FUNCTION public.is_community_manager(p_community uuid, p_user uuid) TO anon;
GRANT ALL ON FUNCTION public.is_community_manager(p_community uuid, p_user uuid) TO authenticated;
GRANT ALL ON FUNCTION public.is_community_manager(p_community uuid, p_user uuid) TO service_role;

GRANT ALL ON FUNCTION public.is_community_member(p_community uuid, p_user uuid) TO anon;
GRANT ALL ON FUNCTION public.is_community_member(p_community uuid, p_user uuid) TO authenticated;
GRANT ALL ON FUNCTION public.is_community_member(p_community uuid, p_user uuid) TO service_role;

REVOKE ALL ON FUNCTION public.is_community_staff(p_community uuid, p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.is_community_staff(p_community uuid, p_user uuid) TO anon;
GRANT ALL ON FUNCTION public.is_community_staff(p_community uuid, p_user uuid) TO authenticated;
GRANT ALL ON FUNCTION public.is_community_staff(p_community uuid, p_user uuid) TO service_role;

GRANT ALL ON FUNCTION public.is_moderator(uid uuid) TO anon;
GRANT ALL ON FUNCTION public.is_moderator(uid uuid) TO authenticated;
GRANT ALL ON FUNCTION public.is_moderator(uid uuid) TO service_role;

GRANT ALL ON FUNCTION public.is_owner(uid uuid) TO anon;
GRANT ALL ON FUNCTION public.is_owner(uid uuid) TO authenticated;
GRANT ALL ON FUNCTION public.is_owner(uid uuid) TO service_role;

GRANT ALL ON FUNCTION public.is_staff() TO anon;
GRANT ALL ON FUNCTION public.is_staff() TO authenticated;
GRANT ALL ON FUNCTION public.is_staff() TO service_role;

REVOKE ALL ON FUNCTION public.list_store_inventory_codes() FROM PUBLIC;
GRANT ALL ON FUNCTION public.list_store_inventory_codes() TO anon;
GRANT ALL ON FUNCTION public.list_store_inventory_codes() TO authenticated;
GRANT ALL ON FUNCTION public.list_store_inventory_codes() TO service_role;

GRANT ALL ON FUNCTION public.mark_my_update_notifications_read() TO anon;
GRANT ALL ON FUNCTION public.mark_my_update_notifications_read() TO authenticated;
GRANT ALL ON FUNCTION public.mark_my_update_notifications_read() TO service_role;

REVOKE ALL ON FUNCTION public.media_bucket_healthcheck_v24_3() FROM PUBLIC;
GRANT ALL ON FUNCTION public.media_bucket_healthcheck_v24_3() TO anon;
GRANT ALL ON FUNCTION public.media_bucket_healthcheck_v24_3() TO authenticated;
GRANT ALL ON FUNCTION public.media_bucket_healthcheck_v24_3() TO service_role;

GRANT ALL ON FUNCTION public.moderation_healthcheck() TO anon;
GRANT ALL ON FUNCTION public.moderation_healthcheck() TO authenticated;
GRANT ALL ON FUNCTION public.moderation_healthcheck() TO service_role;

GRANT ALL ON FUNCTION public.moderation_remove_content(p_target_type text, p_target_id uuid, p_report_id uuid) TO anon;
GRANT ALL ON FUNCTION public.moderation_remove_content(p_target_type text, p_target_id uuid, p_report_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.moderation_remove_content(p_target_type text, p_target_id uuid, p_report_id uuid) TO service_role;

GRANT ALL ON FUNCTION public.moderation_set_report_status(p_report_id uuid, p_semantic text) TO anon;
GRANT ALL ON FUNCTION public.moderation_set_report_status(p_report_id uuid, p_semantic text) TO authenticated;
GRANT ALL ON FUNCTION public.moderation_set_report_status(p_report_id uuid, p_semantic text) TO service_role;

GRANT ALL ON FUNCTION public.my_founding_fan() TO anon;
GRANT ALL ON FUNCTION public.my_founding_fan() TO authenticated;
GRANT ALL ON FUNCTION public.my_founding_fan() TO service_role;

GRANT ALL ON FUNCTION public.my_referral_code() TO anon;
GRANT ALL ON FUNCTION public.my_referral_code() TO authenticated;
GRANT ALL ON FUNCTION public.my_referral_code() TO service_role;

GRANT ALL ON FUNCTION public.notify_comment() TO anon;
GRANT ALL ON FUNCTION public.notify_comment() TO authenticated;
GRANT ALL ON FUNCTION public.notify_comment() TO service_role;

GRANT ALL ON FUNCTION public.notify_direct_message() TO anon;
GRANT ALL ON FUNCTION public.notify_direct_message() TO authenticated;
GRANT ALL ON FUNCTION public.notify_direct_message() TO service_role;

GRANT ALL ON FUNCTION public.notify_follow() TO anon;
GRANT ALL ON FUNCTION public.notify_follow() TO authenticated;
GRANT ALL ON FUNCTION public.notify_follow() TO service_role;

GRANT ALL ON FUNCTION public.notify_followers_on_new_post_r15() TO anon;
GRANT ALL ON FUNCTION public.notify_followers_on_new_post_r15() TO authenticated;
GRANT ALL ON FUNCTION public.notify_followers_on_new_post_r15() TO service_role;

GRANT ALL ON FUNCTION public.notify_like() TO anon;
GRANT ALL ON FUNCTION public.notify_like() TO authenticated;
GRANT ALL ON FUNCTION public.notify_like() TO service_role;

GRANT ALL ON FUNCTION public.purchase_store_item(item_id text) TO anon;
GRANT ALL ON FUNCTION public.purchase_store_item(item_id text) TO authenticated;
GRANT ALL ON FUNCTION public.purchase_store_item(item_id text) TO service_role;

REVOKE ALL ON FUNCTION public.purchase_store_item_code(p_item_code text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.purchase_store_item_code(p_item_code text) TO anon;
GRANT ALL ON FUNCTION public.purchase_store_item_code(p_item_code text) TO authenticated;
GRANT ALL ON FUNCTION public.purchase_store_item_code(p_item_code text) TO service_role;

GRANT ALL ON FUNCTION public.push_healthcheck() TO anon;
GRANT ALL ON FUNCTION public.push_healthcheck() TO authenticated;
GRANT ALL ON FUNCTION public.push_healthcheck() TO service_role;

GRANT ALL ON FUNCTION public.qa_cleanup_artifacts(p_marker text) TO anon;
GRANT ALL ON FUNCTION public.qa_cleanup_artifacts(p_marker text) TO authenticated;
GRANT ALL ON FUNCTION public.qa_cleanup_artifacts(p_marker text) TO service_role;

GRANT ALL ON FUNCTION public.record_game_result(game_name text, score_value integer) TO anon;
GRANT ALL ON FUNCTION public.record_game_result(game_name text, score_value integer) TO authenticated;
GRANT ALL ON FUNCTION public.record_game_result(game_name text, score_value integer) TO service_role;

GRANT ALL ON FUNCTION public.redeem_referral_code(p_code text) TO anon;
GRANT ALL ON FUNCTION public.redeem_referral_code(p_code text) TO authenticated;
GRANT ALL ON FUNCTION public.redeem_referral_code(p_code text) TO service_role;

GRANT ALL ON FUNCTION public.register_push_token(p_token text, p_platform text, p_app_version text) TO anon;
GRANT ALL ON FUNCTION public.register_push_token(p_token text, p_platform text, p_app_version text) TO authenticated;
GRANT ALL ON FUNCTION public.register_push_token(p_token text, p_platform text, p_app_version text) TO service_role;

GRANT ALL ON FUNCTION public.remove_story_from_highlight(p_highlight_id uuid, p_story_id uuid) TO anon;
GRANT ALL ON FUNCTION public.remove_story_from_highlight(p_highlight_id uuid, p_story_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.remove_story_from_highlight(p_highlight_id uuid, p_story_id uuid) TO service_role;

GRANT ALL ON FUNCTION public.report_ticket_after_v10() TO anon;
GRANT ALL ON FUNCTION public.report_ticket_after_v10() TO authenticated;
GRANT ALL ON FUNCTION public.report_ticket_after_v10() TO service_role;

GRANT ALL ON FUNCTION public.report_to_ticket_v10() TO anon;
GRANT ALL ON FUNCTION public.report_to_ticket_v10() TO authenticated;
GRANT ALL ON FUNCTION public.report_to_ticket_v10() TO service_role;

GRANT ALL ON FUNCTION public.request_follow_v10(p_target uuid) TO anon;
GRANT ALL ON FUNCTION public.request_follow_v10(p_target uuid) TO authenticated;
GRANT ALL ON FUNCTION public.request_follow_v10(p_target uuid) TO service_role;

REVOKE ALL ON FUNCTION public.resolve_follow_request(p_request_id bigint, p_accept boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.resolve_follow_request(p_request_id bigint, p_accept boolean) TO anon;
GRANT ALL ON FUNCTION public.resolve_follow_request(p_request_id bigint, p_accept boolean) TO authenticated;
GRANT ALL ON FUNCTION public.resolve_follow_request(p_request_id bigint, p_accept boolean) TO service_role;

REVOKE ALL ON FUNCTION public.resolve_follow_request_by_user(p_requester uuid, p_accept boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.resolve_follow_request_by_user(p_requester uuid, p_accept boolean) TO anon;
GRANT ALL ON FUNCTION public.resolve_follow_request_by_user(p_requester uuid, p_accept boolean) TO authenticated;
GRANT ALL ON FUNCTION public.resolve_follow_request_by_user(p_requester uuid, p_accept boolean) TO service_role;

REVOKE ALL ON FUNCTION public.resolve_login_email(p_username text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.resolve_login_email(p_username text) TO anon;
GRANT ALL ON FUNCTION public.resolve_login_email(p_username text) TO authenticated;
GRANT ALL ON FUNCTION public.resolve_login_email(p_username text) TO service_role;

GRANT ALL ON FUNCTION public.resolve_post_collaboration(p_post_id uuid, p_accept boolean) TO anon;
GRANT ALL ON FUNCTION public.resolve_post_collaboration(p_post_id uuid, p_accept boolean) TO authenticated;
GRANT ALL ON FUNCTION public.resolve_post_collaboration(p_post_id uuid, p_accept boolean) TO service_role;

GRANT ALL ON FUNCTION public.revoke_user_sanctions(p_user uuid) TO anon;
GRANT ALL ON FUNCTION public.revoke_user_sanctions(p_user uuid) TO authenticated;
GRANT ALL ON FUNCTION public.revoke_user_sanctions(p_user uuid) TO service_role;

GRANT ALL ON FUNCTION public.send_mention_notifications(p_usernames text[], p_type text, p_post_id uuid, p_message text) TO anon;
GRANT ALL ON FUNCTION public.send_mention_notifications(p_usernames text[], p_type text, p_post_id uuid, p_message text) TO authenticated;
GRANT ALL ON FUNCTION public.send_mention_notifications(p_usernames text[], p_type text, p_post_id uuid, p_message text) TO service_role;

GRANT ALL ON FUNCTION public.set_app_role(p_user uuid, p_role text) TO anon;
GRANT ALL ON FUNCTION public.set_app_role(p_user uuid, p_role text) TO authenticated;
GRANT ALL ON FUNCTION public.set_app_role(p_user uuid, p_role text) TO service_role;

GRANT ALL ON FUNCTION public.set_push_followed_post_notifications(p_enabled boolean) TO anon;
GRANT ALL ON FUNCTION public.set_push_followed_post_notifications(p_enabled boolean) TO authenticated;
GRANT ALL ON FUNCTION public.set_push_followed_post_notifications(p_enabled boolean) TO service_role;

GRANT ALL ON FUNCTION public.set_push_notification_preferences(p_all_enabled boolean, p_messages boolean, p_likes boolean, p_comments boolean, p_follows boolean, p_matches boolean) TO anon;
GRANT ALL ON FUNCTION public.set_push_notification_preferences(p_all_enabled boolean, p_messages boolean, p_likes boolean, p_comments boolean, p_follows boolean, p_matches boolean) TO authenticated;
GRANT ALL ON FUNCTION public.set_push_notification_preferences(p_all_enabled boolean, p_messages boolean, p_likes boolean, p_comments boolean, p_follows boolean, p_matches boolean) TO service_role;

GRANT ALL ON FUNCTION public.set_updated_at() TO anon;
GRANT ALL ON FUNCTION public.set_updated_at() TO authenticated;
GRANT ALL ON FUNCTION public.set_updated_at() TO service_role;

REVOKE ALL ON FUNCTION public.store_healthcheck_v24_2() FROM PUBLIC;
GRANT ALL ON FUNCTION public.store_healthcheck_v24_2() TO anon;
GRANT ALL ON FUNCTION public.store_healthcheck_v24_2() TO authenticated;
GRANT ALL ON FUNCTION public.store_healthcheck_v24_2() TO service_role;

REVOKE ALL ON FUNCTION public.store_healthcheck_v24_4() FROM PUBLIC;
GRANT ALL ON FUNCTION public.store_healthcheck_v24_4() TO anon;
GRANT ALL ON FUNCTION public.store_healthcheck_v24_4() TO authenticated;
GRANT ALL ON FUNCTION public.store_healthcheck_v24_4() TO service_role;

GRANT ALL ON FUNCTION public.submit_content_report(p_target_type text, p_target_id uuid, p_reason text, p_details text, p_snapshot jsonb) TO anon;
GRANT ALL ON FUNCTION public.submit_content_report(p_target_type text, p_target_id uuid, p_reason text, p_details text, p_snapshot jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.submit_content_report(p_target_type text, p_target_id uuid, p_reason text, p_details text, p_snapshot jsonb) TO service_role;

GRANT ALL ON FUNCTION public.unregister_push_token(p_token text) TO anon;
GRANT ALL ON FUNCTION public.unregister_push_token(p_token text) TO authenticated;
GRANT ALL ON FUNCTION public.unregister_push_token(p_token text) TO service_role;

GRANT ALL ON FUNCTION public.v23_is_close_friend(p_owner uuid, p_viewer uuid) TO anon;
GRANT ALL ON FUNCTION public.v23_is_close_friend(p_owner uuid, p_viewer uuid) TO authenticated;
GRANT ALL ON FUNCTION public.v23_is_close_friend(p_owner uuid, p_viewer uuid) TO service_role;

GRANT ALL ON FUNCTION public.v23_is_following(p_owner uuid, p_viewer uuid) TO anon;
GRANT ALL ON FUNCTION public.v23_is_following(p_owner uuid, p_viewer uuid) TO authenticated;
GRANT ALL ON FUNCTION public.v23_is_following(p_owner uuid, p_viewer uuid) TO service_role;

GRANT ALL ON FUNCTION public.v23_is_moderator(p_user uuid) TO anon;
GRANT ALL ON FUNCTION public.v23_is_moderator(p_user uuid) TO authenticated;
GRANT ALL ON FUNCTION public.v23_is_moderator(p_user uuid) TO service_role;

REVOKE ALL ON FUNCTION public.withdraw_own_support_ticket(p_ticket_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.withdraw_own_support_ticket(p_ticket_id uuid) TO anon;
GRANT ALL ON FUNCTION public.withdraw_own_support_ticket(p_ticket_id uuid) TO authenticated;
GRANT ALL ON FUNCTION public.withdraw_own_support_ticket(p_ticket_id uuid) TO service_role;

GRANT ALL ON TABLE public.app_releases TO anon;
GRANT ALL ON TABLE public.app_releases TO authenticated;
GRANT ALL ON TABLE public.app_releases TO service_role;

GRANT ALL ON TABLE public.blocks TO anon;
GRANT ALL ON TABLE public.blocks TO authenticated;
GRANT ALL ON TABLE public.blocks TO service_role;

GRANT ALL ON TABLE public.close_friends TO anon;
GRANT ALL ON TABLE public.close_friends TO authenticated;
GRANT ALL ON TABLE public.close_friends TO service_role;

GRANT ALL ON TABLE public.collection_items TO anon;
GRANT ALL ON TABLE public.collection_items TO authenticated;
GRANT ALL ON TABLE public.collection_items TO service_role;

GRANT ALL ON TABLE public.comment_likes TO anon;
GRANT ALL ON TABLE public.comment_likes TO authenticated;
GRANT ALL ON TABLE public.comment_likes TO service_role;

GRANT ALL ON TABLE public.comments TO anon;
GRANT ALL ON TABLE public.comments TO authenticated;
GRANT ALL ON TABLE public.comments TO service_role;

GRANT ALL ON TABLE public.communities TO anon;
GRANT ALL ON TABLE public.communities TO authenticated;
GRANT ALL ON TABLE public.communities TO service_role;

GRANT ALL ON TABLE public.community_invites TO anon;
GRANT ALL ON TABLE public.community_invites TO authenticated;
GRANT ALL ON TABLE public.community_invites TO service_role;

GRANT ALL ON TABLE public.community_members TO anon;
GRANT ALL ON TABLE public.community_members TO authenticated;
GRANT ALL ON TABLE public.community_members TO service_role;

GRANT ALL ON TABLE public.community_messages TO anon;
GRANT ALL ON TABLE public.community_messages TO authenticated;
GRANT ALL ON TABLE public.community_messages TO service_role;

GRANT ALL ON TABLE public.content_collections TO anon;
GRANT ALL ON TABLE public.content_collections TO authenticated;
GRANT ALL ON TABLE public.content_collections TO service_role;

GRANT ALL ON TABLE public.content_drafts TO anon;
GRANT ALL ON TABLE public.content_drafts TO authenticated;
GRANT ALL ON TABLE public.content_drafts TO service_role;

GRANT ALL ON TABLE public.content_reports TO anon;
GRANT ALL ON TABLE public.content_reports TO authenticated;
GRANT ALL ON TABLE public.content_reports TO service_role;

GRANT ALL ON TABLE public.conversation_preferences TO anon;
GRANT ALL ON TABLE public.conversation_preferences TO authenticated;
GRANT ALL ON TABLE public.conversation_preferences TO service_role;

GRANT ALL ON TABLE public.culture_user_state TO anon;
GRANT ALL ON TABLE public.culture_user_state TO authenticated;
GRANT ALL ON TABLE public.culture_user_state TO service_role;

GRANT ALL ON TABLE public.daily_missions TO anon;
GRANT ALL ON TABLE public.daily_missions TO authenticated;
GRANT ALL ON TABLE public.daily_missions TO service_role;

GRANT ALL ON TABLE public.daily_tasks TO anon;
GRANT ALL ON TABLE public.daily_tasks TO authenticated;
GRANT ALL ON TABLE public.daily_tasks TO service_role;

GRANT ALL ON TABLE public.direct_messages TO anon;
GRANT ALL ON TABLE public.direct_messages TO authenticated;
GRANT ALL ON TABLE public.direct_messages TO service_role;

GRANT ALL ON TABLE public.dm_conversation_state TO anon;
GRANT ALL ON TABLE public.dm_conversation_state TO authenticated;
GRANT ALL ON TABLE public.dm_conversation_state TO service_role;

GRANT ALL ON TABLE public.fan_match_actions TO anon;
GRANT ALL ON TABLE public.fan_match_actions TO authenticated;
GRANT ALL ON TABLE public.fan_match_actions TO service_role;

GRANT ALL ON TABLE public.fan_matches TO anon;
GRANT ALL ON TABLE public.fan_matches TO authenticated;
GRANT ALL ON TABLE public.fan_matches TO service_role;

GRANT ALL ON TABLE public.favorite_leagues TO anon;
GRANT ALL ON TABLE public.favorite_leagues TO authenticated;
GRANT ALL ON TABLE public.favorite_leagues TO service_role;

GRANT ALL ON TABLE public.favorite_teams TO anon;
GRANT ALL ON TABLE public.favorite_teams TO authenticated;
GRANT ALL ON TABLE public.favorite_teams TO service_role;

GRANT ALL ON TABLE public.follow_requests TO anon;
GRANT ALL ON TABLE public.follow_requests TO authenticated;
GRANT ALL ON TABLE public.follow_requests TO service_role;

GRANT ALL ON SEQUENCE public.follow_requests_id_seq TO anon;
GRANT ALL ON SEQUENCE public.follow_requests_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.follow_requests_id_seq TO service_role;

GRANT ALL ON TABLE public.followed_entities TO anon;
GRANT ALL ON TABLE public.followed_entities TO authenticated;
GRANT ALL ON TABLE public.followed_entities TO service_role;

GRANT ALL ON TABLE public.follows TO anon;
GRANT ALL ON TABLE public.follows TO authenticated;
GRANT ALL ON TABLE public.follows TO service_role;

GRANT ALL ON TABLE public.founding_fans TO anon;
GRANT ALL ON TABLE public.founding_fans TO authenticated;
GRANT ALL ON TABLE public.founding_fans TO service_role;

GRANT ALL ON TABLE public.game_events TO anon;
GRANT ALL ON TABLE public.game_events TO authenticated;
GRANT ALL ON TABLE public.game_events TO service_role;

GRANT ALL ON TABLE public.hidden_posts TO anon;
GRANT ALL ON TABLE public.hidden_posts TO authenticated;
GRANT ALL ON TABLE public.hidden_posts TO service_role;

GRANT ALL ON TABLE public.match_room_messages TO anon;
GRANT ALL ON TABLE public.match_room_messages TO authenticated;
GRANT ALL ON TABLE public.match_room_messages TO service_role;

GRANT ALL ON TABLE public.match_rooms TO anon;
GRANT ALL ON TABLE public.match_rooms TO authenticated;
GRANT ALL ON TABLE public.match_rooms TO service_role;

GRANT ALL ON TABLE public.message_reactions TO anon;
GRANT ALL ON TABLE public.message_reactions TO authenticated;
GRANT ALL ON TABLE public.message_reactions TO service_role;

GRANT ALL ON SEQUENCE public.message_reactions_id_seq TO anon;
GRANT ALL ON SEQUENCE public.message_reactions_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.message_reactions_id_seq TO service_role;

GRANT ALL ON TABLE public.mission_claims TO anon;
GRANT ALL ON TABLE public.mission_claims TO authenticated;
GRANT ALL ON TABLE public.mission_claims TO service_role;

GRANT ALL ON TABLE public.moderation_audit TO anon;
GRANT ALL ON TABLE public.moderation_audit TO authenticated;
GRANT ALL ON TABLE public.moderation_audit TO service_role;

GRANT ALL ON TABLE public.moderation_notes TO anon;
GRANT ALL ON TABLE public.moderation_notes TO authenticated;
GRANT ALL ON TABLE public.moderation_notes TO service_role;

GRANT ALL ON TABLE public.moderation_panel_tombstones TO anon;
GRANT ALL ON TABLE public.moderation_panel_tombstones TO authenticated;
GRANT ALL ON TABLE public.moderation_panel_tombstones TO service_role;

GRANT ALL ON TABLE public.music_tracks TO anon;
GRANT ALL ON TABLE public.music_tracks TO authenticated;
GRANT ALL ON TABLE public.music_tracks TO service_role;

GRANT ALL ON TABLE public.notification_preferences TO anon;
GRANT ALL ON TABLE public.notification_preferences TO authenticated;
GRANT ALL ON TABLE public.notification_preferences TO service_role;

GRANT ALL ON TABLE public.notifications TO anon;
GRANT ALL ON TABLE public.notifications TO authenticated;
GRANT ALL ON TABLE public.notifications TO service_role;

GRANT ALL ON TABLE public.post_bookmarks TO anon;
GRANT ALL ON TABLE public.post_bookmarks TO authenticated;
GRANT ALL ON TABLE public.post_bookmarks TO service_role;

GRANT ALL ON TABLE public.post_collaborators TO anon;
GRANT ALL ON TABLE public.post_collaborators TO authenticated;
GRANT ALL ON TABLE public.post_collaborators TO service_role;

GRANT ALL ON TABLE public.post_likes TO anon;
GRANT ALL ON TABLE public.post_likes TO authenticated;
GRANT ALL ON TABLE public.post_likes TO service_role;

GRANT ALL ON TABLE public.post_locations TO anon;
GRANT ALL ON TABLE public.post_locations TO authenticated;
GRANT ALL ON TABLE public.post_locations TO service_role;

GRANT ALL ON TABLE public.post_mentions TO anon;
GRANT ALL ON TABLE public.post_mentions TO authenticated;
GRANT ALL ON TABLE public.post_mentions TO service_role;

GRANT ALL ON TABLE public.post_poll_votes TO anon;
GRANT ALL ON TABLE public.post_poll_votes TO authenticated;
GRANT ALL ON TABLE public.post_poll_votes TO service_role;

GRANT ALL ON TABLE public.post_polls TO anon;
GRANT ALL ON TABLE public.post_polls TO authenticated;
GRANT ALL ON TABLE public.post_polls TO service_role;

GRANT ALL ON TABLE public.post_reposts TO anon;
GRANT ALL ON TABLE public.post_reposts TO authenticated;
GRANT ALL ON TABLE public.post_reposts TO service_role;

GRANT ALL ON SEQUENCE public.post_reposts_id_seq TO anon;
GRANT ALL ON SEQUENCE public.post_reposts_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.post_reposts_id_seq TO service_role;

GRANT ALL ON TABLE public.post_tags TO anon;
GRANT ALL ON TABLE public.post_tags TO authenticated;
GRANT ALL ON TABLE public.post_tags TO service_role;

GRANT ALL ON TABLE public.posts TO anon;
GRANT ALL ON TABLE public.posts TO authenticated;
GRANT ALL ON TABLE public.posts TO service_role;

GRANT ALL ON TABLE public.profile_pins TO anon;
GRANT ALL ON TABLE public.profile_pins TO authenticated;
GRANT ALL ON TABLE public.profile_pins TO service_role;

GRANT ALL ON TABLE public.profiles TO anon;
GRANT ALL ON TABLE public.profiles TO authenticated;
GRANT ALL ON TABLE public.profiles TO service_role;

GRANT ALL ON TABLE public.push_device_tokens TO anon;
GRANT ALL ON TABLE public.push_device_tokens TO authenticated;
GRANT ALL ON TABLE public.push_device_tokens TO service_role;

GRANT ALL ON TABLE public.push_notification_preferences TO anon;
GRANT ALL ON TABLE public.push_notification_preferences TO authenticated;
GRANT ALL ON TABLE public.push_notification_preferences TO service_role;

GRANT ALL ON TABLE public.push_outbox TO anon;
GRANT ALL ON TABLE public.push_outbox TO authenticated;
GRANT ALL ON TABLE public.push_outbox TO service_role;

GRANT ALL ON TABLE public.reels TO anon;
GRANT ALL ON TABLE public.reels TO authenticated;
GRANT ALL ON TABLE public.reels TO service_role;

GRANT ALL ON TABLE public.referral_codes TO anon;
GRANT ALL ON TABLE public.referral_codes TO authenticated;
GRANT ALL ON TABLE public.referral_codes TO service_role;

GRANT ALL ON TABLE public.referrals TO anon;
GRANT ALL ON TABLE public.referrals TO authenticated;
GRANT ALL ON TABLE public.referrals TO service_role;

GRANT ALL ON TABLE public.reports TO anon;
GRANT ALL ON TABLE public.reports TO authenticated;
GRANT ALL ON TABLE public.reports TO service_role;

GRANT ALL ON TABLE public.reward_ledger TO anon;
GRANT ALL ON TABLE public.reward_ledger TO authenticated;
GRANT ALL ON TABLE public.reward_ledger TO service_role;

GRANT ALL ON TABLE public.saved_drafts TO anon;
GRANT ALL ON TABLE public.saved_drafts TO authenticated;
GRANT ALL ON TABLE public.saved_drafts TO service_role;

GRANT ALL ON TABLE public.store_inventory_v24_2 TO anon;
GRANT ALL ON TABLE public.store_inventory_v24_2 TO authenticated;
GRANT ALL ON TABLE public.store_inventory_v24_2 TO service_role;

GRANT ALL ON TABLE public.store_items TO anon;
GRANT ALL ON TABLE public.store_items TO authenticated;
GRANT ALL ON TABLE public.store_items TO service_role;

GRANT ALL ON TABLE public.stories TO anon;
GRANT ALL ON TABLE public.stories TO authenticated;
GRANT ALL ON TABLE public.stories TO service_role;

GRANT ALL ON TABLE public.story_highlight_items TO anon;
GRANT ALL ON TABLE public.story_highlight_items TO authenticated;
GRANT ALL ON TABLE public.story_highlight_items TO service_role;

GRANT ALL ON TABLE public.story_highlights TO anon;
GRANT ALL ON TABLE public.story_highlights TO authenticated;
GRANT ALL ON TABLE public.story_highlights TO service_role;

GRANT ALL ON TABLE public.story_mutes TO anon;
GRANT ALL ON TABLE public.story_mutes TO authenticated;
GRANT ALL ON TABLE public.story_mutes TO service_role;

GRANT ALL ON TABLE public.story_views TO anon;
GRANT ALL ON TABLE public.story_views TO authenticated;
GRANT ALL ON TABLE public.story_views TO service_role;

GRANT ALL ON TABLE public.support_ticket_messages TO anon;
GRANT ALL ON TABLE public.support_ticket_messages TO authenticated;
GRANT ALL ON TABLE public.support_ticket_messages TO service_role;

GRANT ALL ON TABLE public.support_tickets TO anon;
GRANT ALL ON TABLE public.support_tickets TO authenticated;
GRANT ALL ON TABLE public.support_tickets TO service_role;

GRANT ALL ON TABLE public.task_progress TO anon;
GRANT ALL ON TABLE public.task_progress TO authenticated;
GRANT ALL ON TABLE public.task_progress TO service_role;

GRANT ALL ON TABLE public.user_achievements TO anon;
GRANT ALL ON TABLE public.user_achievements TO authenticated;
GRANT ALL ON TABLE public.user_achievements TO service_role;

GRANT ALL ON TABLE public.user_activity_rewards TO anon;
GRANT ALL ON TABLE public.user_activity_rewards TO authenticated;
GRANT ALL ON TABLE public.user_activity_rewards TO service_role;

GRANT ALL ON TABLE public.user_appearance_settings TO anon;
GRANT ALL ON TABLE public.user_appearance_settings TO authenticated;
GRANT ALL ON TABLE public.user_appearance_settings TO service_role;

GRANT ALL ON TABLE public.user_blocks TO anon;
GRANT ALL ON TABLE public.user_blocks TO authenticated;
GRANT ALL ON TABLE public.user_blocks TO service_role;

GRANT ALL ON TABLE public.user_favorite_leagues TO anon;
GRANT ALL ON TABLE public.user_favorite_leagues TO authenticated;
GRANT ALL ON TABLE public.user_favorite_leagues TO service_role;

GRANT ALL ON SEQUENCE public.user_favorite_leagues_id_seq TO anon;
GRANT ALL ON SEQUENCE public.user_favorite_leagues_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.user_favorite_leagues_id_seq TO service_role;

GRANT ALL ON TABLE public.user_favorite_teams TO anon;
GRANT ALL ON TABLE public.user_favorite_teams TO authenticated;
GRANT ALL ON TABLE public.user_favorite_teams TO service_role;

GRANT ALL ON SEQUENCE public.user_favorite_teams_id_seq TO anon;
GRANT ALL ON SEQUENCE public.user_favorite_teams_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.user_favorite_teams_id_seq TO service_role;

GRANT ALL ON TABLE public.user_game_stats TO anon;
GRANT ALL ON TABLE public.user_game_stats TO authenticated;
GRANT ALL ON TABLE public.user_game_stats TO service_role;

GRANT ALL ON TABLE public.user_interests TO anon;
GRANT ALL ON TABLE public.user_interests TO authenticated;
GRANT ALL ON TABLE public.user_interests TO service_role;

GRANT ALL ON SEQUENCE public.user_interests_id_seq TO anon;
GRANT ALL ON SEQUENCE public.user_interests_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.user_interests_id_seq TO service_role;

GRANT ALL ON TABLE public.user_inventory TO anon;
GRANT ALL ON TABLE public.user_inventory TO authenticated;
GRANT ALL ON TABLE public.user_inventory TO service_role;

GRANT ALL ON TABLE public.user_locations TO anon;
GRANT ALL ON TABLE public.user_locations TO authenticated;
GRANT ALL ON TABLE public.user_locations TO service_role;

GRANT ALL ON TABLE public.user_mission_progress TO anon;
GRANT ALL ON TABLE public.user_mission_progress TO authenticated;
GRANT ALL ON TABLE public.user_mission_progress TO service_role;

GRANT ALL ON TABLE public.user_mutes TO anon;
GRANT ALL ON TABLE public.user_mutes TO authenticated;
GRANT ALL ON TABLE public.user_mutes TO service_role;

GRANT ALL ON TABLE public.user_presence TO anon;
GRANT ALL ON TABLE public.user_presence TO authenticated;
GRANT ALL ON TABLE public.user_presence TO service_role;

GRANT ALL ON TABLE public.user_privacy_settings TO anon;
GRANT ALL ON TABLE public.user_privacy_settings TO authenticated;
GRANT ALL ON TABLE public.user_privacy_settings TO service_role;

GRANT ALL ON TABLE public.user_sanctions TO anon;
GRANT ALL ON TABLE public.user_sanctions TO authenticated;
GRANT ALL ON TABLE public.user_sanctions TO service_role;



ALTER TABLE ONLY public.app_releases
    ADD CONSTRAINT app_releases_build_number_key UNIQUE (build_number);

ALTER TABLE ONLY public.app_releases
    ADD CONSTRAINT app_releases_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.blocks
    ADD CONSTRAINT blocks_pkey PRIMARY KEY (blocker_id, blocked_id);

ALTER TABLE ONLY public.collection_items
    ADD CONSTRAINT collection_items_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.comment_likes
    ADD CONSTRAINT comment_likes_pkey PRIMARY KEY (comment_id, user_id);

ALTER TABLE ONLY public.comments
    ADD CONSTRAINT comments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.communities
    ADD CONSTRAINT communities_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.communities
    ADD CONSTRAINT communities_slug_key UNIQUE (slug);

ALTER TABLE ONLY public.community_invites
    ADD CONSTRAINT community_invites_community_id_invitee_id_key UNIQUE (community_id, invitee_id);

ALTER TABLE ONLY public.community_invites
    ADD CONSTRAINT community_invites_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.community_members
    ADD CONSTRAINT community_members_pkey PRIMARY KEY (community_id, user_id);

ALTER TABLE ONLY public.community_messages
    ADD CONSTRAINT community_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.content_collections
    ADD CONSTRAINT content_collections_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.content_drafts
    ADD CONSTRAINT content_drafts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.content_reports
    ADD CONSTRAINT content_reports_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.conversation_preferences
    ADD CONSTRAINT conversation_preferences_pkey PRIMARY KEY (user_id, other_user_id);

ALTER TABLE ONLY public.daily_missions
    ADD CONSTRAINT daily_missions_code_key UNIQUE (code);

ALTER TABLE ONLY public.daily_missions
    ADD CONSTRAINT daily_missions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.daily_tasks
    ADD CONSTRAINT daily_tasks_code_key UNIQUE (code);

ALTER TABLE ONLY public.daily_tasks
    ADD CONSTRAINT daily_tasks_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.direct_messages
    ADD CONSTRAINT direct_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.dm_conversation_state
    ADD CONSTRAINT dm_conversation_state_pkey PRIMARY KEY (user_id, peer_id);

ALTER TABLE ONLY public.fan_match_actions
    ADD CONSTRAINT fan_match_actions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.fan_match_actions
    ADD CONSTRAINT fan_match_actions_user_id_target_user_id_key UNIQUE (user_id, target_user_id);

ALTER TABLE ONLY public.fan_matches
    ADD CONSTRAINT fan_matches_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.fan_matches
    ADD CONSTRAINT fan_matches_user_a_user_b_key UNIQUE (user_a, user_b);

ALTER TABLE ONLY public.favorite_leagues
    ADD CONSTRAINT favorite_leagues_pkey PRIMARY KEY (user_id, league);

ALTER TABLE ONLY public.favorite_teams
    ADD CONSTRAINT favorite_teams_pkey PRIMARY KEY (user_id, team);

ALTER TABLE ONLY public.follow_requests
    ADD CONSTRAINT follow_requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.follow_requests
    ADD CONSTRAINT follow_requests_requester_id_target_id_key UNIQUE (requester_id, target_id);

ALTER TABLE ONLY public.follows
    ADD CONSTRAINT follows_pkey PRIMARY KEY (follower_id, following_id);

ALTER TABLE ONLY public.founding_fans
    ADD CONSTRAINT founding_fans_founder_number_key UNIQUE (founder_number);

ALTER TABLE ONLY public.founding_fans
    ADD CONSTRAINT founding_fans_pkey PRIMARY KEY (user_id);

ALTER TABLE ONLY public.game_events
    ADD CONSTRAINT game_events_pkey PRIMARY KEY (user_id, event_key);

ALTER TABLE ONLY public.hidden_posts
    ADD CONSTRAINT hidden_posts_pkey PRIMARY KEY (user_id, post_id);

ALTER TABLE ONLY public.match_room_messages
    ADD CONSTRAINT match_room_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.match_rooms
    ADD CONSTRAINT match_rooms_external_match_id_key UNIQUE (external_match_id);

ALTER TABLE ONLY public.match_rooms
    ADD CONSTRAINT match_rooms_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.message_reactions
    ADD CONSTRAINT message_reactions_message_id_user_id_emoji_key UNIQUE (message_id, user_id, emoji);

ALTER TABLE ONLY public.message_reactions
    ADD CONSTRAINT message_reactions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.mission_claims
    ADD CONSTRAINT mission_claims_pkey PRIMARY KEY (user_id, mission_id, claim_day);

ALTER TABLE ONLY public.moderation_audit
    ADD CONSTRAINT moderation_audit_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.moderation_notes
    ADD CONSTRAINT moderation_notes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.moderation_panel_tombstones
    ADD CONSTRAINT moderation_panel_tombstones_pkey PRIMARY KEY (entity_type, entity_id);

ALTER TABLE ONLY public.music_tracks
    ADD CONSTRAINT music_tracks_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.notification_preferences
    ADD CONSTRAINT notification_preferences_pkey PRIMARY KEY (user_id);

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.post_bookmarks
    ADD CONSTRAINT post_bookmarks_pkey PRIMARY KEY (user_id, post_id);

ALTER TABLE ONLY public.post_likes
    ADD CONSTRAINT post_likes_pkey PRIMARY KEY (post_id, user_id);

ALTER TABLE ONLY public.post_locations
    ADD CONSTRAINT post_locations_pkey PRIMARY KEY (post_id);

ALTER TABLE ONLY public.post_poll_votes
    ADD CONSTRAINT post_poll_votes_pkey PRIMARY KEY (post_id, user_id);

ALTER TABLE ONLY public.post_polls
    ADD CONSTRAINT post_polls_pkey PRIMARY KEY (post_id);

ALTER TABLE ONLY public.post_reposts
    ADD CONSTRAINT post_reposts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.post_reposts
    ADD CONSTRAINT post_reposts_post_id_user_id_key UNIQUE (post_id, user_id);

ALTER TABLE ONLY public.posts
    ADD CONSTRAINT posts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_username_key UNIQUE (username);

ALTER TABLE ONLY public.push_device_tokens
    ADD CONSTRAINT push_device_tokens_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.push_device_tokens
    ADD CONSTRAINT push_device_tokens_token_key UNIQUE (token);

ALTER TABLE ONLY public.push_notification_preferences
    ADD CONSTRAINT push_notification_preferences_pkey PRIMARY KEY (user_id);

ALTER TABLE ONLY public.push_outbox
    ADD CONSTRAINT push_outbox_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.reels
    ADD CONSTRAINT reels_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.referral_codes
    ADD CONSTRAINT referral_codes_code_key UNIQUE (code);

ALTER TABLE ONLY public.referral_codes
    ADD CONSTRAINT referral_codes_pkey PRIMARY KEY (user_id);

ALTER TABLE ONLY public.referrals
    ADD CONSTRAINT referrals_invitee_id_key UNIQUE (invitee_id);

ALTER TABLE ONLY public.referrals
    ADD CONSTRAINT referrals_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.reports
    ADD CONSTRAINT reports_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.reward_ledger
    ADD CONSTRAINT reward_ledger_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.saved_drafts
    ADD CONSTRAINT saved_drafts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.store_inventory_v24_2
    ADD CONSTRAINT store_inventory_v24_2_pkey PRIMARY KEY (user_id, item_code);

ALTER TABLE ONLY public.store_items
    ADD CONSTRAINT store_items_code_key UNIQUE (code);

ALTER TABLE ONLY public.store_items
    ADD CONSTRAINT store_items_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.stories
    ADD CONSTRAINT stories_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.story_highlights
    ADD CONSTRAINT story_highlights_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.story_mutes
    ADD CONSTRAINT story_mutes_pkey PRIMARY KEY (user_id, muted_user_id);

ALTER TABLE ONLY public.story_views
    ADD CONSTRAINT story_views_pkey PRIMARY KEY (story_id, viewer_id);

ALTER TABLE ONLY public.support_ticket_messages
    ADD CONSTRAINT support_ticket_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.support_tickets
    ADD CONSTRAINT support_tickets_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.task_progress
    ADD CONSTRAINT task_progress_pkey PRIMARY KEY (user_id, task_id, period_key);

ALTER TABLE ONLY public.user_achievements
    ADD CONSTRAINT user_achievements_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.user_achievements
    ADD CONSTRAINT user_achievements_user_id_code_key UNIQUE (user_id, code);

ALTER TABLE ONLY public.user_activity_rewards
    ADD CONSTRAINT user_activity_rewards_pkey PRIMARY KEY (user_id, event_key);

ALTER TABLE ONLY public.user_appearance_settings
    ADD CONSTRAINT user_appearance_settings_pkey PRIMARY KEY (user_id);

ALTER TABLE ONLY public.user_blocks
    ADD CONSTRAINT user_blocks_pkey PRIMARY KEY (blocker_id, blocked_id);

ALTER TABLE ONLY public.user_favorite_leagues
    ADD CONSTRAINT user_favorite_leagues_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.user_favorite_leagues
    ADD CONSTRAINT user_favorite_leagues_user_id_external_league_id_key UNIQUE (user_id, external_league_id);

ALTER TABLE ONLY public.user_favorite_teams
    ADD CONSTRAINT user_favorite_teams_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.user_favorite_teams
    ADD CONSTRAINT user_favorite_teams_user_id_external_team_id_key UNIQUE (user_id, external_team_id);

ALTER TABLE ONLY public.user_game_stats
    ADD CONSTRAINT user_game_stats_pkey PRIMARY KEY (user_id);

ALTER TABLE ONLY public.user_interests
    ADD CONSTRAINT user_interests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.user_interests
    ADD CONSTRAINT user_interests_user_id_sport_key UNIQUE (user_id, sport);

ALTER TABLE ONLY public.user_inventory
    ADD CONSTRAINT user_inventory_pkey PRIMARY KEY (user_id, item_id);

ALTER TABLE ONLY public.user_locations
    ADD CONSTRAINT user_locations_pkey PRIMARY KEY (user_id);

ALTER TABLE ONLY public.user_mission_progress
    ADD CONSTRAINT user_mission_progress_pkey PRIMARY KEY (user_id, mission_id, day);

ALTER TABLE ONLY public.user_mutes
    ADD CONSTRAINT user_mutes_pkey PRIMARY KEY (user_id, target_user_id);

ALTER TABLE ONLY public.user_presence
    ADD CONSTRAINT user_presence_pkey PRIMARY KEY (user_id);

ALTER TABLE ONLY public.user_privacy_settings
    ADD CONSTRAINT user_privacy_settings_pkey PRIMARY KEY (user_id);

ALTER TABLE ONLY public.user_sanctions
    ADD CONSTRAINT user_sanctions_pkey PRIMARY KEY (id);

CREATE UNIQUE INDEX blocks_pair_uq ON public.blocks USING btree (blocker_id, blocked_id);

CREATE INDEX bookmarks_post_id_idx ON public.post_bookmarks USING btree (post_id);

CREATE UNIQUE INDEX close_friends_owner_friend_uidx ON public.close_friends USING btree (owner_id, friend_id);

CREATE UNIQUE INDEX collection_items_uidx ON public.collection_items USING btree (collection_id, item_type, item_id);

CREATE INDEX comments_post_id_idx ON public.comments USING btree (post_id);

CREATE INDEX comments_post_idx ON public.comments USING btree (post_id, created_at);

CREATE UNIQUE INDEX community_invites_uidx ON public.community_invites USING btree (community_id, invitee_id);

CREATE INDEX community_members_community_status_idx ON public.community_members USING btree (community_id, status);

CREATE UNIQUE INDEX community_members_unique_idx ON public.community_members USING btree (community_id, user_id);

CREATE INDEX community_members_user_idx ON public.community_members USING btree (user_id);

CREATE INDEX community_messages_community_created_idx ON public.community_messages USING btree (community_id, created_at);

CREATE UNIQUE INDEX culture_user_state_uidx ON public.culture_user_state USING btree (user_id, item_key);

CREATE INDEX direct_messages_receiver_idx ON public.direct_messages USING btree (receiver_id, created_at DESC);

CREATE INDEX direct_messages_receiver_read_idx ON public.direct_messages USING btree (receiver_id, is_read, created_at DESC);

CREATE INDEX direct_messages_sender_created_idx ON public.direct_messages USING btree (sender_id, created_at DESC);

CREATE INDEX direct_messages_sender_idx ON public.direct_messages USING btree (sender_id, created_at DESC);

CREATE INDEX favorite_leagues_user_idx ON public.user_favorite_leagues USING btree (user_id);

CREATE INDEX favorite_teams_user_idx ON public.user_favorite_teams USING btree (user_id);

CREATE UNIQUE INDEX follow_requests_pair_uq ON public.follow_requests USING btree (requester_id, target_id);

CREATE UNIQUE INDEX follow_requests_requester_target_unique ON public.follow_requests USING btree (requester_id, target_id);

CREATE INDEX follow_requests_target_idx ON public.follow_requests USING btree (target_id, status);

CREATE UNIQUE INDEX follow_requests_unique_pair ON public.follow_requests USING btree (requester_id, target_id);

CREATE UNIQUE INDEX followed_entities_uidx ON public.followed_entities USING btree (user_id, entity_type, entity_key);

CREATE INDEX follows_following_id_idx ON public.follows USING btree (following_id);

CREATE INDEX follows_following_idx ON public.follows USING btree (following_id);

CREATE UNIQUE INDEX follows_pair_uq ON public.follows USING btree (follower_id, following_id);

CREATE UNIQUE INDEX follows_unique_pair ON public.follows USING btree (follower_id, following_id);

CREATE INDEX idx_comments_post_created ON public.comments USING btree (post_id, created_at);

CREATE INDEX idx_community_members_community_status ON public.community_members USING btree (community_id, status);

CREATE INDEX idx_community_members_user ON public.community_members USING btree (user_id);

CREATE INDEX idx_content_drafts_user_updated_v24_3 ON public.content_drafts USING btree (user_id, updated_at DESC);

CREATE INDEX idx_dm_conversation_state_user_v2441 ON public.dm_conversation_state USING btree (user_id, updated_at DESC);

CREATE INDEX idx_dm_receiver_created_v24_3 ON public.direct_messages USING btree (receiver_id, created_at DESC);

CREATE INDEX idx_dm_sender_created_v24_3 ON public.direct_messages USING btree (sender_id, created_at DESC);

CREATE INDEX idx_fan_actions_user ON public.fan_match_actions USING btree (user_id, created_at DESC);

CREATE INDEX idx_follows_follower ON public.follows USING btree (follower_id);

CREATE INDEX idx_follows_following ON public.follows USING btree (following_id);

CREATE INDEX idx_notifications_user_created ON public.notifications USING btree (user_id, created_at DESC);

CREATE INDEX idx_posts_user_created ON public.posts USING btree (user_id, created_at DESC);

CREATE INDEX idx_posts_user_published_v24_3 ON public.posts USING btree (user_id, published_at DESC);

CREATE INDEX idx_reports_status_created ON public.reports USING btree (status, created_at DESC);

CREATE INDEX idx_reposts_user_created ON public.post_reposts USING btree (user_id, created_at DESC);

CREATE INDEX idx_stories_expires_at ON public.stories USING btree (expires_at);

CREATE INDEX idx_stories_user_expires ON public.stories USING btree (user_id, expires_at DESC);

CREATE INDEX idx_story_views_story_created ON public.story_views USING btree (story_id, created_at DESC);

CREATE INDEX idx_user_sanctions_user_active ON public.user_sanctions USING btree (user_id, active);

CREATE UNIQUE INDEX notifications_pending_follow_request_unique ON public.notifications USING btree (user_id, actor_id, type) WHERE (type = 'follow_request'::text);

CREATE INDEX notifications_user_created_idx ON public.notifications USING btree (user_id, created_at DESC);

CREATE UNIQUE INDEX post_collaborators_uidx ON public.post_collaborators USING btree (post_id, user_id);

CREATE INDEX post_likes_user_idx ON public.post_likes USING btree (user_id);

CREATE UNIQUE INDEX post_mentions_uidx ON public.post_mentions USING btree (post_id, user_id);

CREATE UNIQUE INDEX post_tags_uidx ON public.post_tags USING btree (post_id, tag);

CREATE INDEX posts_created_at_idx ON public.posts USING btree (created_at DESC);

CREATE INDEX posts_topic_created_idx ON public.posts USING btree (topic, created_at DESC);

CREATE INDEX posts_user_created_idx ON public.posts USING btree (user_id, created_at DESC);

CREATE INDEX posts_user_id_idx ON public.posts USING btree (user_id);

CREATE INDEX posts_visibility_created_idx ON public.posts USING btree (visibility, created_at DESC);

CREATE UNIQUE INDEX profile_pins_position_uidx ON public.profile_pins USING btree (user_id, "position");

CREATE UNIQUE INDEX profile_pins_user_post_uidx ON public.profile_pins USING btree (user_id, post_id);

CREATE INDEX profiles_username_idx ON public.profiles USING btree (username);

CREATE UNIQUE INDEX profiles_username_lower_uq ON public.profiles USING btree (lower(username));

CREATE INDEX push_device_tokens_user_active_idx ON public.push_device_tokens USING btree (user_id, is_active);

CREATE INDEX push_outbox_pending_idx ON public.push_outbox USING btree (created_at) WHERE (sent_at IS NULL);

CREATE UNIQUE INDEX push_outbox_source_unique ON public.push_outbox USING btree (source_table, source_id, user_id);

CREATE INDEX reports_status_created_idx ON public.reports USING btree (status, created_at DESC);

CREATE INDEX stories_user_expiry_idx ON public.stories USING btree (user_id, expires_at DESC);

CREATE UNIQUE INDEX story_highlight_items_uidx ON public.story_highlight_items USING btree (highlight_id, story_id);

CREATE INDEX support_ticket_messages_ticket_idx ON public.support_ticket_messages USING btree (ticket_id, created_at);

CREATE INDEX support_user_created_idx ON public.support_tickets USING btree (user_id, created_at DESC);

CREATE INDEX user_interests_user_idx ON public.user_interests USING btree (user_id);

CREATE UNIQUE INDEX user_mutes_owner_muted_uidx ON public.user_mutes USING btree (owner_id, muted_user_id);

CREATE INDEX user_sanctions_active_idx ON public.user_sanctions USING btree (user_id, active, ends_at);

CREATE TRIGGER baseball_notify_comment AFTER INSERT ON public.comments FOR EACH ROW EXECUTE FUNCTION public.baseball_social_notification();

CREATE TRIGGER baseball_notify_dm AFTER INSERT ON public.direct_messages FOR EACH ROW EXECUTE FUNCTION public.baseball_social_notification();

CREATE TRIGGER baseball_notify_follow AFTER INSERT ON public.follows FOR EACH ROW EXECUTE FUNCTION public.baseball_social_notification();

CREATE TRIGGER baseball_notify_like AFTER INSERT ON public.post_likes FOR EACH ROW EXECUTE FUNCTION public.baseball_social_notification();

CREATE TRIGGER baseball_notify_repost AFTER INSERT ON public.post_reposts FOR EACH ROW EXECUTE FUNCTION public.baseball_social_notification();

CREATE TRIGGER profiles_set_updated_at BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER push_outbox_fcm_webhook AFTER INSERT ON public.push_outbox FOR EACH ROW EXECUTE FUNCTION public.call_fcm_push();

CREATE TRIGGER reports_snapshot_v10 BEFORE INSERT ON public.reports FOR EACH ROW EXECUTE FUNCTION public.report_to_ticket_v10();

CREATE TRIGGER reports_ticket_v10 AFTER INSERT ON public.reports FOR EACH ROW EXECUTE FUNCTION public.report_ticket_after_v10();

CREATE TRIGGER trg_announce_app_release_v24_4 AFTER INSERT ON public.app_releases FOR EACH ROW EXECUTE FUNCTION public.announce_app_release_v24_4();

CREATE TRIGGER trg_baseball_sanction_guard BEFORE INSERT OR UPDATE ON public.comments FOR EACH ROW EXECUTE FUNCTION public.baseball_enforce_write_sanction();

CREATE TRIGGER trg_baseball_sanction_guard BEFORE INSERT OR UPDATE ON public.community_messages FOR EACH ROW EXECUTE FUNCTION public.baseball_enforce_write_sanction();

CREATE TRIGGER trg_baseball_sanction_guard BEFORE INSERT OR UPDATE ON public.direct_messages FOR EACH ROW EXECUTE FUNCTION public.baseball_enforce_write_sanction();

CREATE TRIGGER trg_baseball_sanction_guard BEFORE INSERT OR UPDATE ON public.posts FOR EACH ROW EXECUTE FUNCTION public.baseball_enforce_write_sanction();

CREATE TRIGGER trg_baseball_sanction_guard BEFORE INSERT OR UPDATE ON public.stories FOR EACH ROW EXECUTE FUNCTION public.baseball_enforce_write_sanction();

CREATE TRIGGER trg_baseball_story_expiry BEFORE INSERT ON public.stories FOR EACH ROW EXECUTE FUNCTION public.baseball_story_expiry();

CREATE TRIGGER trg_direct_messages_push_outbox AFTER INSERT ON public.direct_messages FOR EACH ROW EXECUTE FUNCTION public.enqueue_direct_message_push();

CREATE TRIGGER trg_notifications_push_outbox AFTER INSERT ON public.notifications FOR EACH ROW EXECUTE FUNCTION public.enqueue_notification_push();

CREATE TRIGGER trg_notify_comment AFTER INSERT ON public.comments FOR EACH ROW EXECUTE FUNCTION public.notify_comment();

CREATE TRIGGER trg_notify_direct_message AFTER INSERT ON public.direct_messages FOR EACH ROW EXECUTE FUNCTION public.notify_direct_message();

CREATE TRIGGER trg_notify_follow AFTER INSERT ON public.follows FOR EACH ROW EXECUTE FUNCTION public.notify_follow();

CREATE TRIGGER trg_notify_followers_new_post_r15 AFTER INSERT ON public.posts FOR EACH ROW EXECUTE FUNCTION public.notify_followers_on_new_post_r15();

CREATE TRIGGER trg_notify_like AFTER INSERT ON public.post_likes FOR EACH ROW EXECUTE FUNCTION public.notify_like();

ALTER TABLE ONLY public.blocks
    ADD CONSTRAINT blocks_blocked_id_fkey FOREIGN KEY (blocked_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.blocks
    ADD CONSTRAINT blocks_blocker_id_fkey FOREIGN KEY (blocker_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.close_friends
    ADD CONSTRAINT close_friends_friend_id_fkey FOREIGN KEY (friend_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.close_friends
    ADD CONSTRAINT close_friends_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.collection_items
    ADD CONSTRAINT collection_items_collection_id_fkey FOREIGN KEY (collection_id) REFERENCES public.content_collections(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.collection_items
    ADD CONSTRAINT collection_items_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.comment_likes
    ADD CONSTRAINT comment_likes_comment_id_fkey FOREIGN KEY (comment_id) REFERENCES public.comments(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.comment_likes
    ADD CONSTRAINT comment_likes_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.comments
    ADD CONSTRAINT comments_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES public.comments(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.comments
    ADD CONSTRAINT comments_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.comments
    ADD CONSTRAINT comments_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communities
    ADD CONSTRAINT communities_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id);

ALTER TABLE ONLY public.community_invites
    ADD CONSTRAINT community_invites_community_id_fkey FOREIGN KEY (community_id) REFERENCES public.communities(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.community_invites
    ADD CONSTRAINT community_invites_invitee_id_fkey FOREIGN KEY (invitee_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.community_invites
    ADD CONSTRAINT community_invites_inviter_id_fkey FOREIGN KEY (inviter_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.community_members
    ADD CONSTRAINT community_members_community_id_fkey FOREIGN KEY (community_id) REFERENCES public.communities(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.community_members
    ADD CONSTRAINT community_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.community_messages
    ADD CONSTRAINT community_messages_community_id_fkey FOREIGN KEY (community_id) REFERENCES public.communities(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.community_messages
    ADD CONSTRAINT community_messages_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.content_collections
    ADD CONSTRAINT content_collections_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.content_drafts
    ADD CONSTRAINT content_drafts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.content_reports
    ADD CONSTRAINT content_reports_reporter_id_fkey FOREIGN KEY (reporter_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.conversation_preferences
    ADD CONSTRAINT conversation_preferences_other_user_id_fkey FOREIGN KEY (other_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.conversation_preferences
    ADD CONSTRAINT conversation_preferences_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.culture_user_state
    ADD CONSTRAINT culture_user_state_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.direct_messages
    ADD CONSTRAINT direct_messages_receiver_id_fkey FOREIGN KEY (receiver_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.direct_messages
    ADD CONSTRAINT direct_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.fan_match_actions
    ADD CONSTRAINT fan_match_actions_target_user_id_fkey FOREIGN KEY (target_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.fan_match_actions
    ADD CONSTRAINT fan_match_actions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.fan_matches
    ADD CONSTRAINT fan_matches_user_a_fkey FOREIGN KEY (user_a) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.fan_matches
    ADD CONSTRAINT fan_matches_user_b_fkey FOREIGN KEY (user_b) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.favorite_leagues
    ADD CONSTRAINT favorite_leagues_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.favorite_teams
    ADD CONSTRAINT favorite_teams_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.follow_requests
    ADD CONSTRAINT follow_requests_requester_id_fkey FOREIGN KEY (requester_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.follow_requests
    ADD CONSTRAINT follow_requests_target_id_fkey FOREIGN KEY (target_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.followed_entities
    ADD CONSTRAINT followed_entities_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.follows
    ADD CONSTRAINT follows_follower_id_fkey FOREIGN KEY (follower_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.follows
    ADD CONSTRAINT follows_following_id_fkey FOREIGN KEY (following_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.founding_fans
    ADD CONSTRAINT founding_fans_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.game_events
    ADD CONSTRAINT game_events_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hidden_posts
    ADD CONSTRAINT hidden_posts_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hidden_posts
    ADD CONSTRAINT hidden_posts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.match_room_messages
    ADD CONSTRAINT match_room_messages_room_id_fkey FOREIGN KEY (room_id) REFERENCES public.match_rooms(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.match_room_messages
    ADD CONSTRAINT match_room_messages_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.message_reactions
    ADD CONSTRAINT message_reactions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.mission_claims
    ADD CONSTRAINT mission_claims_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.moderation_audit
    ADD CONSTRAINT moderation_audit_staff_id_fkey FOREIGN KEY (staff_id) REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.moderation_notes
    ADD CONSTRAINT moderation_notes_staff_id_fkey FOREIGN KEY (staff_id) REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.moderation_notes
    ADD CONSTRAINT moderation_notes_target_user_id_fkey FOREIGN KEY (target_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.notification_preferences
    ADD CONSTRAINT notification_preferences_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_bookmarks
    ADD CONSTRAINT post_bookmarks_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_bookmarks
    ADD CONSTRAINT post_bookmarks_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_collaborators
    ADD CONSTRAINT post_collaborators_invited_by_fkey FOREIGN KEY (invited_by) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_collaborators
    ADD CONSTRAINT post_collaborators_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_collaborators
    ADD CONSTRAINT post_collaborators_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_likes
    ADD CONSTRAINT post_likes_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_likes
    ADD CONSTRAINT post_likes_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_mentions
    ADD CONSTRAINT post_mentions_mentioned_by_fkey FOREIGN KEY (mentioned_by) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_mentions
    ADD CONSTRAINT post_mentions_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_mentions
    ADD CONSTRAINT post_mentions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_poll_votes
    ADD CONSTRAINT post_poll_votes_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_poll_votes
    ADD CONSTRAINT post_poll_votes_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_polls
    ADD CONSTRAINT post_polls_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_reposts
    ADD CONSTRAINT post_reposts_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_reposts
    ADD CONSTRAINT post_reposts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.post_tags
    ADD CONSTRAINT post_tags_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.posts
    ADD CONSTRAINT posts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.profile_pins
    ADD CONSTRAINT profile_pins_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.profile_pins
    ADD CONSTRAINT profile_pins_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.push_device_tokens
    ADD CONSTRAINT push_device_tokens_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.push_notification_preferences
    ADD CONSTRAINT push_notification_preferences_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.push_outbox
    ADD CONSTRAINT push_outbox_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.reels
    ADD CONSTRAINT reels_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.referral_codes
    ADD CONSTRAINT referral_codes_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.referrals
    ADD CONSTRAINT referrals_invitee_id_fkey FOREIGN KEY (invitee_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.referrals
    ADD CONSTRAINT referrals_inviter_id_fkey FOREIGN KEY (inviter_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.reports
    ADD CONSTRAINT reports_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.reports
    ADD CONSTRAINT reports_reporter_id_fkey FOREIGN KEY (reporter_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.reward_ledger
    ADD CONSTRAINT reward_ledger_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.saved_drafts
    ADD CONSTRAINT saved_drafts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.stories
    ADD CONSTRAINT stories_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.story_highlight_items
    ADD CONSTRAINT story_highlight_items_highlight_id_fkey FOREIGN KEY (highlight_id) REFERENCES public.story_highlights(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.story_highlight_items
    ADD CONSTRAINT story_highlight_items_story_id_fkey FOREIGN KEY (story_id) REFERENCES public.stories(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.story_highlights
    ADD CONSTRAINT story_highlights_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.story_mutes
    ADD CONSTRAINT story_mutes_muted_user_id_fkey FOREIGN KEY (muted_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.story_mutes
    ADD CONSTRAINT story_mutes_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.story_views
    ADD CONSTRAINT story_views_story_id_fkey FOREIGN KEY (story_id) REFERENCES public.stories(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.story_views
    ADD CONSTRAINT story_views_viewer_id_fkey FOREIGN KEY (viewer_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.support_ticket_messages
    ADD CONSTRAINT support_ticket_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.support_ticket_messages
    ADD CONSTRAINT support_ticket_messages_ticket_id_fkey FOREIGN KEY (ticket_id) REFERENCES public.support_tickets(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.support_tickets
    ADD CONSTRAINT support_tickets_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.support_tickets
    ADD CONSTRAINT support_tickets_report_id_fkey FOREIGN KEY (report_id) REFERENCES public.reports(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.support_tickets
    ADD CONSTRAINT support_tickets_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.task_progress
    ADD CONSTRAINT task_progress_task_id_fkey FOREIGN KEY (task_id) REFERENCES public.daily_tasks(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.task_progress
    ADD CONSTRAINT task_progress_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_achievements
    ADD CONSTRAINT user_achievements_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_activity_rewards
    ADD CONSTRAINT user_activity_rewards_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_appearance_settings
    ADD CONSTRAINT user_appearance_settings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_blocks
    ADD CONSTRAINT user_blocks_blocked_id_fkey FOREIGN KEY (blocked_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_blocks
    ADD CONSTRAINT user_blocks_blocker_id_fkey FOREIGN KEY (blocker_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_favorite_leagues
    ADD CONSTRAINT user_favorite_leagues_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_favorite_teams
    ADD CONSTRAINT user_favorite_teams_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_game_stats
    ADD CONSTRAINT user_game_stats_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_interests
    ADD CONSTRAINT user_interests_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_inventory
    ADD CONSTRAINT user_inventory_item_id_fkey FOREIGN KEY (item_id) REFERENCES public.store_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_inventory
    ADD CONSTRAINT user_inventory_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_locations
    ADD CONSTRAINT user_locations_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_mission_progress
    ADD CONSTRAINT user_mission_progress_mission_id_fkey FOREIGN KEY (mission_id) REFERENCES public.daily_missions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_mission_progress
    ADD CONSTRAINT user_mission_progress_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_mutes
    ADD CONSTRAINT user_mutes_muted_user_id_fkey FOREIGN KEY (muted_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_mutes
    ADD CONSTRAINT user_mutes_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_mutes
    ADD CONSTRAINT user_mutes_target_user_id_fkey FOREIGN KEY (target_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_mutes
    ADD CONSTRAINT user_mutes_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_presence
    ADD CONSTRAINT user_presence_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_privacy_settings
    ADD CONSTRAINT user_privacy_settings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_sanctions
    ADD CONSTRAINT user_sanctions_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id);

ALTER TABLE ONLY public.user_sanctions
    ADD CONSTRAINT user_sanctions_issued_by_fkey FOREIGN KEY (issued_by) REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_sanctions
    ADD CONSTRAINT user_sanctions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

CREATE POLICY "Users can delete own profile" ON public.profiles FOR DELETE TO authenticated USING ((auth.uid() = id));

CREATE POLICY "Users can insert own profile" ON public.profiles FOR INSERT TO authenticated WITH CHECK ((auth.uid() = id));

CREATE POLICY "Users can update own profile" ON public.profiles FOR UPDATE TO authenticated USING ((auth.uid() = id)) WITH CHECK ((auth.uid() = id));

CREATE POLICY "Users can view profiles" ON public.profiles FOR SELECT TO authenticated USING (true);

CREATE POLICY "actor can create notification" ON public.notifications FOR INSERT TO authenticated WITH CHECK (((actor_id = auth.uid()) AND (user_id <> auth.uid())));

ALTER TABLE public.app_releases ENABLE ROW LEVEL SECURITY;

CREATE POLICY app_releases_read_active ON public.app_releases FOR SELECT TO anon, authenticated USING ((is_active = true));

CREATE POLICY "appearance own" ON public.user_appearance_settings USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY baseball_final_bookmarks_own ON public.post_bookmarks TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY baseball_final_comment_likes_read ON public.comment_likes FOR SELECT TO authenticated USING (true);

CREATE POLICY baseball_final_comment_likes_write ON public.comment_likes TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY baseball_final_hidden_own ON public.hidden_posts TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY baseball_final_notifications_insert ON public.notifications FOR INSERT TO authenticated WITH CHECK (((actor_id = auth.uid()) OR public.is_moderator()));

CREATE POLICY baseball_final_notifications_read ON public.notifications FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY baseball_final_notifications_update ON public.notifications FOR UPDATE TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY baseball_final_stories_delete ON public.stories FOR DELETE TO authenticated USING (((user_id = auth.uid()) OR public.is_moderator()));

CREATE POLICY baseball_final_stories_insert ON public.stories FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));

CREATE POLICY baseball_final_stories_read ON public.stories FOR SELECT TO authenticated USING (((user_id = auth.uid()) OR (visibility = 'public'::text) OR (EXISTS ( SELECT 1
   FROM public.follows f
  WHERE ((f.follower_id = auth.uid()) AND (f.following_id = stories.user_id))))));

CREATE POLICY baseball_final_stories_update ON public.stories FOR UPDATE TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY baseball_final_story_views_insert ON public.story_views FOR INSERT TO authenticated WITH CHECK ((viewer_id = auth.uid()));

CREATE POLICY baseball_final_story_views_owner ON public.story_views FOR SELECT TO authenticated USING (((viewer_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM public.stories s
  WHERE ((s.id = story_views.story_id) AND (s.user_id = auth.uid()))))));

CREATE POLICY baseball_sanctions_read_own_or_staff ON public.user_sanctions FOR SELECT TO authenticated USING (((user_id = auth.uid()) OR public.baseball_is_staff()));

CREATE POLICY baseball_story_views_insert_own ON public.story_views FOR INSERT TO authenticated WITH CHECK ((viewer_id = auth.uid()));

CREATE POLICY baseball_story_views_read ON public.story_views FOR SELECT TO authenticated USING (((viewer_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM public.stories s
  WHERE ((s.id = story_views.story_id) AND (s.user_id = auth.uid()))))));

ALTER TABLE public.blocks ENABLE ROW LEVEL SECURITY;

CREATE POLICY "blocks own" ON public.blocks USING ((auth.uid() = blocker_id)) WITH CHECK ((auth.uid() = blocker_id));

CREATE POLICY "blocks own read" ON public.user_blocks FOR SELECT USING ((auth.uid() = blocker_id));

CREATE POLICY "blocks own write" ON public.user_blocks USING ((auth.uid() = blocker_id)) WITH CHECK ((auth.uid() = blocker_id));

CREATE POLICY bookmarks_delete_own ON public.post_bookmarks FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY bookmarks_insert_own ON public.post_bookmarks FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY bookmarks_read_own ON public.post_bookmarks FOR SELECT TO authenticated USING ((auth.uid() = user_id));

ALTER TABLE public.close_friends ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.collection_items ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.comment_likes ENABLE ROW LEVEL SECURITY;

CREATE POLICY comment_likes_delete_own ON public.comment_likes FOR DELETE TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY comment_likes_insert_own ON public.comment_likes FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));

CREATE POLICY comment_likes_read ON public.comment_likes FOR SELECT TO authenticated USING (true);

ALTER TABLE public.comments ENABLE ROW LEVEL SECURITY;

CREATE POLICY comments_delete_own ON public.comments FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY comments_insert_own ON public.comments FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY comments_mod_delete ON public.comments FOR DELETE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.is_moderator = true)))));

CREATE POLICY comments_mod_read ON public.comments FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.is_moderator = true)))));

CREATE POLICY comments_read ON public.comments FOR SELECT TO authenticated USING (true);

ALTER TABLE public.communities ENABLE ROW LEVEL SECURITY;

CREATE POLICY communities_delete ON public.communities FOR DELETE TO authenticated USING ((created_by = auth.uid()));

CREATE POLICY communities_insert ON public.communities FOR INSERT TO authenticated WITH CHECK ((created_by = auth.uid()));

CREATE POLICY communities_read ON public.communities FOR SELECT TO authenticated USING (((NOT COALESCE(is_hidden, false)) OR (created_by = auth.uid()) OR public.is_community_member(id)));

CREATE POLICY communities_update ON public.communities FOR UPDATE TO authenticated USING (((created_by = auth.uid()) OR public.is_community_manager(id))) WITH CHECK (((created_by = auth.uid()) OR public.is_community_manager(id)));

ALTER TABLE public.community_invites ENABLE ROW LEVEL SECURITY;

CREATE POLICY community_invites_create ON public.community_invites FOR INSERT TO authenticated WITH CHECK (((inviter_id = auth.uid()) AND public.is_community_member(community_id)));

CREATE POLICY community_invites_delete ON public.community_invites FOR DELETE TO authenticated USING (((invitee_id = auth.uid()) OR (inviter_id = auth.uid()) OR public.is_community_manager(community_id)));

CREATE POLICY community_invites_read ON public.community_invites FOR SELECT TO authenticated USING (((invitee_id = auth.uid()) OR (inviter_id = auth.uid()) OR public.is_community_manager(community_id)));

CREATE POLICY community_invites_update ON public.community_invites FOR UPDATE TO authenticated USING (((invitee_id = auth.uid()) OR (inviter_id = auth.uid()) OR public.is_community_manager(community_id)));

ALTER TABLE public.community_members ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.community_messages ENABLE ROW LEVEL SECURITY;

CREATE POLICY community_messages_delete ON public.community_messages FOR DELETE TO authenticated USING (((user_id = auth.uid()) OR public.is_community_manager(community_id)));

CREATE POLICY community_messages_read ON public.community_messages FOR SELECT TO authenticated USING (public.is_community_member(community_id));

CREATE POLICY community_messages_send ON public.community_messages FOR INSERT TO authenticated WITH CHECK (((user_id = auth.uid()) AND public.is_community_member(community_id)));

ALTER TABLE public.content_collections ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.content_drafts ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.content_reports ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.conversation_preferences ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.culture_user_state ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.daily_missions ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.daily_tasks ENABLE ROW LEVEL SECURITY;

CREATE POLICY "delete own notifications" ON public.notifications FOR DELETE TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY delete_own ON public.comments FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY delete_own ON public.favorite_leagues FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY delete_own ON public.favorite_teams FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY delete_own ON public.post_bookmarks FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY delete_own ON public.post_likes FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY delete_own ON public.posts FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY delete_own ON public.user_interests FOR DELETE TO authenticated USING ((auth.uid() = user_id));

ALTER TABLE public.direct_messages ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.dm_conversation_state ENABLE ROW LEVEL SECURITY;

CREATE POLICY dm_conversation_state_delete_own ON public.dm_conversation_state FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY dm_conversation_state_insert_own ON public.dm_conversation_state FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY dm_conversation_state_select_own ON public.dm_conversation_state FOR SELECT TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY dm_conversation_state_update_own ON public.dm_conversation_state FOR UPDATE TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY dm_insert_sender ON public.direct_messages FOR INSERT WITH CHECK (((auth.uid() = sender_id) AND (sender_id <> receiver_id)));

CREATE POLICY dm_select_participants ON public.direct_messages FOR SELECT USING (((auth.uid() = sender_id) OR (auth.uid() = receiver_id)));

CREATE POLICY dm_update_receiver ON public.direct_messages FOR UPDATE USING ((auth.uid() = receiver_id)) WITH CHECK ((auth.uid() = receiver_id));

CREATE POLICY "drafts own" ON public.saved_drafts USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY events_read ON public.game_events FOR SELECT TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY "fan actions own" ON public.fan_match_actions USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY "fan matches create participant" ON public.fan_matches FOR INSERT WITH CHECK (((auth.uid() = user_a) OR (auth.uid() = user_b)));

CREATE POLICY "fan matches participants" ON public.fan_matches FOR SELECT USING (((auth.uid() = user_a) OR (auth.uid() = user_b)));

ALTER TABLE public.fan_match_actions ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.fan_matches ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.favorite_leagues ENABLE ROW LEVEL SECURITY;

CREATE POLICY favorite_leagues_delete_own ON public.user_favorite_leagues FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY favorite_leagues_insert_own ON public.user_favorite_leagues FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY favorite_leagues_select ON public.user_favorite_leagues FOR SELECT USING (true);

ALTER TABLE public.favorite_teams ENABLE ROW LEVEL SECURITY;

CREATE POLICY favorite_teams_delete_own ON public.user_favorite_teams FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY favorite_teams_insert_own ON public.user_favorite_teams FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY favorite_teams_select ON public.user_favorite_teams FOR SELECT USING (true);

ALTER TABLE public.follow_requests ENABLE ROW LEVEL SECURITY;

CREATE POLICY follow_requests_create_own ON public.follow_requests FOR INSERT TO authenticated WITH CHECK (((requester_id = auth.uid()) AND (requester_id <> target_id) AND (status = 'pending'::text)));

CREATE POLICY follow_requests_delete_parties ON public.follow_requests FOR DELETE TO authenticated USING (((requester_id = auth.uid()) OR (target_id = auth.uid())));

CREATE POLICY follow_requests_read_parties ON public.follow_requests FOR SELECT TO authenticated USING (((requester_id = auth.uid()) OR (target_id = auth.uid())));

CREATE POLICY follow_requests_target_update ON public.follow_requests FOR UPDATE TO authenticated USING ((target_id = auth.uid())) WITH CHECK ((target_id = auth.uid()));

ALTER TABLE public.followed_entities ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.follows ENABLE ROW LEVEL SECURITY;

CREATE POLICY follows_delete ON public.follows FOR DELETE TO authenticated USING (((follower_id = auth.uid()) OR (following_id = auth.uid())));

CREATE POLICY follows_delete_final ON public.follows FOR DELETE TO authenticated USING (((follower_id = auth.uid()) OR (following_id = auth.uid())));

CREATE POLICY follows_insert ON public.follows FOR INSERT TO authenticated WITH CHECK (((follower_id = auth.uid()) AND (follower_id <> following_id)));

CREATE POLICY follows_insert_final ON public.follows FOR INSERT TO authenticated WITH CHECK (((follower_id = auth.uid()) AND (follower_id <> following_id)));

CREATE POLICY follows_read ON public.follows FOR SELECT TO authenticated USING (true);

CREATE POLICY follows_select_final ON public.follows FOR SELECT TO authenticated USING (true);

CREATE POLICY "founding fans public read" ON public.founding_fans FOR SELECT USING (true);

ALTER TABLE public.founding_fans ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.game_events ENABLE ROW LEVEL SECURITY;

CREATE POLICY game_insert ON public.user_game_stats FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY game_read ON public.user_game_stats FOR SELECT TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY game_update ON public.user_game_stats FOR UPDATE TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

ALTER TABLE public.hidden_posts ENABLE ROW LEVEL SECURITY;

CREATE POLICY insert_own ON public.comments FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY insert_own ON public.favorite_leagues FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY insert_own ON public.favorite_teams FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY insert_own ON public.post_bookmarks FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY insert_own ON public.post_likes FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY insert_own ON public.posts FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY insert_own ON public.profiles FOR INSERT TO authenticated WITH CHECK ((auth.uid() = id));

CREATE POLICY insert_own ON public.user_game_stats FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY insert_own ON public.user_interests FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY interests_delete_own ON public.user_interests FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY interests_insert_own ON public.user_interests FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY interests_select ON public.user_interests FOR SELECT USING (true);

CREATE POLICY "inventory own" ON public.user_inventory FOR SELECT USING ((auth.uid() = user_id));

CREATE POLICY "inventory own read" ON public.user_inventory FOR SELECT USING ((auth.uid() = user_id));

CREATE POLICY likes_delete_own ON public.post_likes FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY likes_insert_own ON public.post_likes FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY likes_select ON public.post_likes FOR SELECT TO authenticated USING (true);

CREATE POLICY "location own" ON public.user_locations USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

ALTER TABLE public.match_room_messages ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.match_rooms ENABLE ROW LEVEL SECURITY;

CREATE POLICY members_delete ON public.community_members FOR DELETE TO authenticated USING (((user_id = auth.uid()) OR public.is_community_manager(community_id)));

CREATE POLICY members_join ON public.community_members FOR INSERT TO authenticated WITH CHECK (((user_id = auth.uid()) OR public.is_community_manager(community_id)));

CREATE POLICY members_read ON public.community_members FOR SELECT TO authenticated USING (((user_id = auth.uid()) OR public.is_community_member(community_id) OR public.is_community_manager(community_id)));

CREATE POLICY members_update ON public.community_members FOR UPDATE TO authenticated USING (((user_id = auth.uid()) OR public.is_community_manager(community_id))) WITH CHECK (((user_id = auth.uid()) OR public.is_community_manager(community_id)));

ALTER TABLE public.message_reactions ENABLE ROW LEVEL SECURITY;

CREATE POLICY "mission own read" ON public.mission_claims FOR SELECT USING ((auth.uid() = user_id));

ALTER TABLE public.mission_claims ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.moderation_audit ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.moderation_notes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.moderation_panel_tombstones ENABLE ROW LEVEL SECURITY;

CREATE POLICY moderation_tombstones_staff_read ON public.moderation_panel_tombstones FOR SELECT TO authenticated USING (((deleted_by = auth.uid()) OR public.baseball_is_staff_v24_5()));

ALTER TABLE public.music_tracks ENABLE ROW LEVEL SECURITY;

CREATE POLICY notif_delete ON public.notifications FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY notif_read ON public.notifications FOR SELECT TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY notif_update ON public.notifications FOR UPDATE TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY "notification prefs own" ON public.notification_preferences USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY notification_actor_insert ON public.notifications FOR INSERT WITH CHECK (((auth.uid() = actor_id) AND (user_id <> actor_id)));

ALTER TABLE public.notification_preferences ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

CREATE POLICY notifications_insert_authenticated ON public.notifications FOR INSERT TO authenticated WITH CHECK ((actor_id = auth.uid()));

CREATE POLICY notifications_read_own ON public.notifications FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY notifications_update_own ON public.notifications FOR UPDATE TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY "poll owner insert" ON public.post_polls FOR INSERT WITH CHECK ((EXISTS ( SELECT 1
   FROM public.posts p
  WHERE ((p.id = post_polls.post_id) AND (p.user_id = auth.uid())))));

CREATE POLICY "poll vote own" ON public.post_poll_votes FOR INSERT WITH CHECK ((auth.uid() = user_id));

CREATE POLICY "poll vote update own" ON public.post_poll_votes FOR UPDATE USING ((auth.uid() = user_id));

CREATE POLICY "poll votes readable" ON public.post_poll_votes FOR SELECT USING (true);

CREATE POLICY "polls readable" ON public.post_polls FOR SELECT USING (true);

ALTER TABLE public.post_bookmarks ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.post_collaborators ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.post_likes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.post_locations ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.post_mentions ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.post_poll_votes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.post_polls ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.post_reposts ENABLE ROW LEVEL SECURITY;

CREATE POLICY post_reposts_delete_own ON public.post_reposts FOR DELETE TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY post_reposts_insert_own ON public.post_reposts FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));

CREATE POLICY post_reposts_read ON public.post_reposts FOR SELECT TO authenticated USING (true);

ALTER TABLE public.post_tags ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.posts ENABLE ROW LEVEL SECURITY;

CREATE POLICY posts_delete_own ON public.posts FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY posts_insert_own ON public.posts FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY posts_mod_read ON public.posts FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.is_moderator = true)))));

CREATE POLICY posts_mod_update ON public.posts FOR UPDATE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.is_moderator = true))))) WITH CHECK (true);

CREATE POLICY posts_select ON public.posts FOR SELECT TO authenticated USING (true);

CREATE POLICY posts_update_own ON public.posts FOR UPDATE TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY "presence own write" ON public.user_presence USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY "privacy own" ON public.user_privacy_settings USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

ALTER TABLE public.profile_pins ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

CREATE POLICY profiles_insert_own ON public.profiles FOR INSERT TO authenticated WITH CHECK ((auth.uid() = id));

CREATE POLICY profiles_public_read ON public.profiles FOR SELECT TO authenticated USING (true);

CREATE POLICY profiles_read ON public.profiles FOR SELECT TO authenticated USING (true);

CREATE POLICY profiles_select ON public.profiles FOR SELECT USING (true);

CREATE POLICY profiles_update_own ON public.profiles FOR UPDATE TO authenticated USING ((auth.uid() = id)) WITH CHECK ((auth.uid() = id));

CREATE POLICY "push prefs own read" ON public.push_notification_preferences FOR SELECT USING ((auth.uid() = user_id));

CREATE POLICY "push prefs own write" ON public.push_notification_preferences USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY "push tokens own read" ON public.push_device_tokens FOR SELECT USING ((auth.uid() = user_id));

ALTER TABLE public.push_device_tokens ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.push_notification_preferences ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.push_outbox ENABLE ROW LEVEL SECURITY;

CREATE POLICY read ON public.comments FOR SELECT TO authenticated USING (true);

CREATE POLICY read ON public.favorite_leagues FOR SELECT TO authenticated USING (true);

CREATE POLICY read ON public.favorite_teams FOR SELECT TO authenticated USING (true);

CREATE POLICY read ON public.post_bookmarks FOR SELECT TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY read ON public.post_likes FOR SELECT TO authenticated USING (true);

CREATE POLICY read ON public.posts FOR SELECT TO authenticated USING (true);

CREATE POLICY read ON public.profiles FOR SELECT TO authenticated USING (true);

CREATE POLICY read ON public.user_game_stats FOR SELECT TO authenticated USING (true);

CREATE POLICY read ON public.user_interests FOR SELECT TO authenticated USING (true);

CREATE POLICY "read own notifications" ON public.notifications FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY "read own rewards" ON public.user_activity_rewards FOR SELECT TO authenticated USING ((auth.uid() = user_id));

ALTER TABLE public.reels ENABLE ROW LEVEL SECURITY;

CREATE POLICY "referral own read" ON public.referral_codes FOR SELECT USING ((auth.uid() = user_id));

ALTER TABLE public.referral_codes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.referrals ENABLE ROW LEVEL SECURITY;

CREATE POLICY "referrals own read" ON public.referrals FOR SELECT USING (((auth.uid() = inviter_id) OR (auth.uid() = invitee_id)));

ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;

CREATE POLICY "reports own" ON public.content_reports USING ((auth.uid() = reporter_id)) WITH CHECK ((auth.uid() = reporter_id));

CREATE POLICY reports_insert_own ON public.reports FOR INSERT TO authenticated WITH CHECK ((reporter_id = auth.uid()));

CREATE POLICY reports_read ON public.reports FOR SELECT TO authenticated USING (((reporter_id = auth.uid()) OR public.has_staff_role()));

CREATE POLICY reports_staff_update ON public.reports FOR UPDATE TO authenticated USING (public.has_staff_role()) WITH CHECK (public.has_staff_role());

CREATE POLICY repost_own_delete ON public.post_reposts FOR DELETE TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY repost_own_insert ON public.post_reposts FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));

CREATE POLICY repost_read ON public.post_reposts FOR SELECT TO authenticated USING (true);

CREATE POLICY reposts_delete_own ON public.post_reposts FOR DELETE TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY reposts_insert_own ON public.post_reposts FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));

CREATE POLICY reposts_read ON public.post_reposts FOR SELECT TO authenticated USING (true);

ALTER TABLE public.reward_ledger ENABLE ROW LEVEL SECURITY;

CREATE POLICY "rewards read own" ON public.reward_ledger FOR SELECT USING ((auth.uid() = user_id));

CREATE POLICY sanctions_self_read ON public.user_sanctions FOR SELECT TO authenticated USING (((user_id = auth.uid()) OR public.is_staff()));

ALTER TABLE public.saved_drafts ENABLE ROW LEVEL SECURITY;

CREATE POLICY "store readable" ON public.store_items FOR SELECT USING ((active = true));

ALTER TABLE public.store_inventory_v24_2 ENABLE ROW LEVEL SECURITY;

CREATE POLICY store_inventory_v24_2_select_own ON public.store_inventory_v24_2 FOR SELECT TO authenticated USING ((auth.uid() = user_id));

ALTER TABLE public.store_items ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.stories ENABLE ROW LEVEL SECURITY;

CREATE POLICY stories_delete_own ON public.stories FOR DELETE TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY stories_insert_own ON public.stories FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));

CREATE POLICY stories_mod_delete ON public.stories FOR DELETE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.is_moderator = true)))));

CREATE POLICY stories_mod_read ON public.stories FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.is_moderator = true)))));

CREATE POLICY stories_read_authenticated ON public.stories FOR SELECT TO authenticated USING ((created_at > (now() - '24:00:00'::interval)));

ALTER TABLE public.story_highlight_items ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.story_highlights ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.story_mutes ENABLE ROW LEVEL SECURITY;

CREATE POLICY story_mutes_own ON public.story_mutes TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

ALTER TABLE public.story_views ENABLE ROW LEVEL SECURITY;

CREATE POLICY story_views_insert_self ON public.story_views FOR INSERT TO authenticated WITH CHECK ((viewer_id = auth.uid()));

CREATE POLICY story_views_select_owner_or_self ON public.story_views FOR SELECT TO authenticated USING (((viewer_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM public.stories s
  WHERE ((s.id = story_views.story_id) AND (s.user_id = auth.uid()))))));

CREATE POLICY story_views_update_self ON public.story_views FOR UPDATE TO authenticated USING ((viewer_id = auth.uid())) WITH CHECK ((viewer_id = auth.uid()));

ALTER TABLE public.support_ticket_messages ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.support_tickets ENABLE ROW LEVEL SECURITY;

CREATE POLICY "task progress own" ON public.task_progress USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

ALTER TABLE public.task_progress ENABLE ROW LEVEL SECURITY;

CREATE POLICY "tasks readable" ON public.daily_tasks FOR SELECT USING ((active = true));

CREATE POLICY ticket_messages_create ON public.support_ticket_messages FOR INSERT TO authenticated WITH CHECK (((sender_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM public.support_tickets t
  WHERE ((t.id = support_ticket_messages.ticket_id) AND ((t.user_id = auth.uid()) OR public.has_staff_role()))))));

CREATE POLICY ticket_messages_read ON public.support_ticket_messages FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.support_tickets t
  WHERE ((t.id = support_ticket_messages.ticket_id) AND ((t.user_id = auth.uid()) OR public.has_staff_role())))));

CREATE POLICY tickets_create ON public.support_tickets FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));

CREATE POLICY tickets_read ON public.support_tickets FOR SELECT TO authenticated USING (((user_id = auth.uid()) OR public.has_staff_role()));

CREATE POLICY tickets_user_update ON public.support_tickets FOR UPDATE TO authenticated USING (((user_id = auth.uid()) OR public.has_staff_role())) WITH CHECK (((user_id = auth.uid()) OR public.has_staff_role()));

CREATE POLICY "update own notifications" ON public.notifications FOR UPDATE TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY update_own ON public.posts FOR UPDATE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY update_own ON public.profiles FOR UPDATE TO authenticated USING ((auth.uid() = id)) WITH CHECK ((auth.uid() = id));

CREATE POLICY update_own ON public.user_game_stats FOR UPDATE TO authenticated USING ((auth.uid() = user_id));

ALTER TABLE public.user_achievements ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_activity_rewards ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_appearance_settings ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_blocks ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_favorite_leagues ENABLE ROW LEVEL SECURITY;

CREATE POLICY user_favorite_leagues_delete ON public.user_favorite_leagues FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY user_favorite_leagues_insert ON public.user_favorite_leagues FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY user_favorite_leagues_read ON public.user_favorite_leagues FOR SELECT TO authenticated USING ((auth.uid() = user_id));

ALTER TABLE public.user_favorite_teams ENABLE ROW LEVEL SECURITY;

CREATE POLICY user_favorite_teams_delete ON public.user_favorite_teams FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY user_favorite_teams_insert ON public.user_favorite_teams FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY user_favorite_teams_read ON public.user_favorite_teams FOR SELECT TO authenticated USING ((auth.uid() = user_id));

ALTER TABLE public.user_game_stats ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_interests ENABLE ROW LEVEL SECURITY;

CREATE POLICY user_interests_delete ON public.user_interests FOR DELETE TO authenticated USING ((auth.uid() = user_id));

CREATE POLICY user_interests_insert ON public.user_interests FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

CREATE POLICY user_interests_read ON public.user_interests FOR SELECT TO authenticated USING ((auth.uid() = user_id));

ALTER TABLE public.user_inventory ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_locations ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_mission_progress ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_mutes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_presence ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_privacy_settings ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_sanctions ENABLE ROW LEVEL SECURITY;

CREATE POLICY v23r_close_friends ON public.close_friends TO authenticated USING ((owner_id = auth.uid())) WITH CHECK ((owner_id = auth.uid()));

CREATE POLICY v23r_collab_insert ON public.post_collaborators FOR INSERT TO authenticated WITH CHECK ((invited_by = auth.uid()));

CREATE POLICY v23r_collab_read ON public.post_collaborators FOR SELECT TO authenticated USING (((user_id = auth.uid()) OR (invited_by = auth.uid())));

CREATE POLICY v23r_collab_update ON public.post_collaborators FOR UPDATE TO authenticated USING (((user_id = auth.uid()) OR (invited_by = auth.uid()))) WITH CHECK (((user_id = auth.uid()) OR (invited_by = auth.uid())));

CREATE POLICY v23r_collection_items ON public.collection_items TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY v23r_collections ON public.content_collections TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY v23r_culture ON public.culture_user_state TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY v23r_drafts ON public.content_drafts TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY v23r_entities ON public.followed_entities TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY v23r_highlight_items_read ON public.story_highlight_items FOR SELECT TO authenticated USING (true);

CREATE POLICY v23r_highlight_items_write ON public.story_highlight_items TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.story_highlights h
  WHERE ((h.id = story_highlight_items.highlight_id) AND (h.user_id = auth.uid()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.story_highlights h
  WHERE ((h.id = story_highlight_items.highlight_id) AND (h.user_id = auth.uid())))));

CREATE POLICY v23r_highlights_read ON public.story_highlights FOR SELECT TO authenticated USING (true);

CREATE POLICY v23r_highlights_write ON public.story_highlights TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY v23r_mentions_insert ON public.post_mentions FOR INSERT TO authenticated WITH CHECK ((mentioned_by = auth.uid()));

CREATE POLICY v23r_mentions_read ON public.post_mentions FOR SELECT TO authenticated USING (true);

CREATE POLICY v23r_mod_audit ON public.moderation_audit FOR SELECT TO authenticated USING (public.v23_is_moderator(auth.uid()));

CREATE POLICY v23r_mod_notes ON public.moderation_notes TO authenticated USING (public.v23_is_moderator(auth.uid())) WITH CHECK (public.v23_is_moderator(auth.uid()));

CREATE POLICY v23r_music_read ON public.music_tracks FOR SELECT TO authenticated USING (COALESCE(active, true));

CREATE POLICY v23r_pins ON public.profile_pins TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY v23r_sanctions_read ON public.user_sanctions FOR SELECT TO authenticated USING (((user_id = auth.uid()) OR public.v23_is_moderator(auth.uid())));

CREATE POLICY v23r_tags_read ON public.post_tags FOR SELECT TO authenticated USING (true);

CREATE POLICY v23r_tags_write ON public.post_tags TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.posts p
  WHERE ((p.id = post_tags.post_id) AND (p.user_id = auth.uid()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.posts p
  WHERE ((p.id = post_tags.post_id) AND (p.user_id = auth.uid())))));

CREATE POLICY v23r_user_mutes ON public.user_mutes TO authenticated USING ((owner_id = auth.uid())) WITH CHECK ((owner_id = auth.uid()));

