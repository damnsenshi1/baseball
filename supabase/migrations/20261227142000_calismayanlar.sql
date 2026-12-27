-- Uygulamada düğmesi olup veritabanı izin vermediği için sessizce çalışmayan özellikler

-- 1) Kullanıcı susturma: eski sütunlar zorunlu olduğu için kayıt hiç oluşmuyordu
delete from public.user_mutes where owner_id is null or muted_user_id is null;
alter table public.user_mutes drop constraint user_mutes_pkey;
alter table public.user_mutes alter column user_id drop not null, alter column target_user_id drop not null,
  alter column owner_id set not null, alter column muted_user_id set not null;
alter table public.user_mutes add primary key (owner_id, muted_user_id);

-- 2) Yorumunu ve topluluk mesajını düzenleme (yalnızca metin değişebilir)
create or replace function public.guard_text_edit() returns trigger language plpgsql set search_path = public as $$
declare v_text text;
begin
  if current_user not in ('authenticated','anon') then return new; end if;
  if tg_table_name = 'comments' then
    v_text := new.content; new := old; new.content := v_text; new.updated_at := now();
  else
    v_text := new.body; new := old; new.body := v_text; new.edited_at := now();
  end if;
  return new;
end $$;
create trigger guard_text_edit before update on public.comments for each row execute function public.guard_text_edit();
create trigger guard_text_edit before update on public.community_messages for each row execute function public.guard_text_edit();
create policy comments_update_own on public.comments for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy community_messages_update_own on public.community_messages for update to authenticated
  using (user_id = auth.uid() and public.is_community_member(community_id)) with check (user_id = auth.uid());

-- Gönderi sahibi kendi gönderisindeki yorumu kaldırabilir
create policy comments_delete_post_owner on public.comments for delete to authenticated
  using (exists (select 1 from public.posts p where p.id = post_id and p.user_id = auth.uid()));

-- 3) Yalnızca fotoğraflı yorum ve mesaj
alter table public.comments drop constraint comments_content_check;
alter table public.comments add constraint comments_content_check
  check (char_length(content) <= 1000 and (char_length(content) >= 1 or coalesce(media_url,'') <> ''));
alter table public.direct_messages drop constraint direct_messages_body_check;
alter table public.direct_messages add constraint direct_messages_body_check
  check (char_length(body) <= 2000 and (char_length(body) >= 1 or coalesce(media_url,'') <> ''));

alter table public.posts drop constraint posts_content_check;
alter table public.posts add constraint posts_content_check check (char_length(content) <= 2000);

-- Hikâye, mesaj ve topluluk şikâyeti de kaydedilebilsin
alter table public.reports drop constraint reports_target_type_check;
alter table public.reports add constraint reports_target_type_check
  check (target_type in ('post','reel','comment','reply','user','profile','story','message','community','community_message','content'));

-- 4) Kendi mesajını ve mesaj tepkisini geri alma
create policy dm_delete_sender on public.direct_messages for delete to authenticated using (sender_id = auth.uid());

-- 5) Topluluk katılma isteği ve davet
create or replace function public.resolve_community_request(p_community uuid, p_user uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_community_manager(p_community) then raise exception 'Bu işlem için yönetici olmalısın'; end if;
  if p_accept then
    update community_members set status='active', role='member' where community_id=p_community and user_id=p_user and status='pending';
  else
    delete from community_members where community_id=p_community and user_id=p_user and status='pending';
  end if;
end $$;
create or replace function public.decline_community_invite(p_invite uuid) returns void
language sql security definer set search_path = public as $$
  update community_invites set status='declined' where id=p_invite and invitee_id=auth.uid() and status='pending'
$$;

-- 6) Maç bildirim tercihleri
create or replace function public.set_push_match_notification_preferences(
  p_match_starting boolean, p_match_started boolean, p_goal boolean, p_opponent_goal boolean,
  p_halftime boolean, p_red_card boolean, p_match_end boolean, p_spoiler_mode boolean) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return false; end if;
  insert into push_notification_preferences as t (user_id, match_starting, match_started, goal, opponent_goal, halftime, red_card, match_end, spoiler_mode)
  values (auth.uid(), coalesce(p_match_starting,true), coalesce(p_match_started,true), coalesce(p_goal,true), coalesce(p_opponent_goal,true),
          coalesce(p_halftime,true), coalesce(p_red_card,true), coalesce(p_match_end,true), coalesce(p_spoiler_mode,false))
  on conflict (user_id) do update set match_starting=excluded.match_starting, match_started=excluded.match_started, goal=excluded.goal,
    opponent_goal=excluded.opponent_goal, halftime=excluded.halftime, red_card=excluded.red_card, match_end=excluded.match_end,
    spoiler_mode=excluded.spoiler_mode, updated_at=now();
  return true;
end $$;

-- Takip isteği bildirilir (kabul bildirimi zaten var)
create or replace function public.notify_follow_request() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    if new.status = 'pending' then
      delete from notifications where user_id = new.target_id and actor_id = new.requester_id and type = 'follow_request';
      perform _notify(new.target_id, new.requester_id, 'follow_request', null, 'seni takip etmek istiyor');
    end if;
    return new;
  end if;
  delete from notifications where user_id = old.target_id and actor_id = old.requester_id and type = 'follow_request';
  return coalesce(new, old);
end $$;
revoke execute on function public.notify_follow_request() from public, anon;
drop trigger if exists notify_follow_request on public.follow_requests;
create trigger notify_follow_request after insert or delete or update of status on public.follow_requests for each row execute function public.notify_follow_request();

-- 7) Yönetim işlemlerinin kaydı
create or replace function public.v23_audit(p_action text, p_target_type text, p_target_id text, p_details jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_staff_role() then raise exception 'Yetkin yok'; end if;
  insert into moderation_audit(staff_id, action, target_type, target_id, details) values (auth.uid(), p_action, p_target_type, p_target_id, coalesce(p_details,'{}'::jsonb));
end $$;

do $$ declare f text; begin
  foreach f in array array['v23_audit(text,text,text,jsonb)','resolve_community_request(uuid,uuid,boolean)','decline_community_invite(uuid)',
    'set_push_match_notification_preferences(boolean,boolean,boolean,boolean,boolean,boolean,boolean,boolean)'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop; end $$;
