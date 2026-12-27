-- Telefon bildirimi: başlık, metin, açılacak ekran, ortak anahtar ve dakikalık maç işi.

create or replace function public.enqueue_notification_push() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_name text := ''; v_title text := 'BASEBALL'; v_route text; v_body text; v_kind text := lower(coalesce(new.type::text,'')); v_hide boolean := false;
begin
  if new.user_id is null or (new.actor_id = new.user_id and v_kind not in ('app_update','system')) or v_kind = 'dm' or v_kind like '%message%'
     or not public._push_type_enabled(new.user_id, v_kind) then return new; end if;
  select coalesce(spoiler_mode,false) into v_hide from push_notification_preferences where user_id = new.user_id;
  if new.actor_id is not null then
    select coalesce(nullif(trim(display_name),''), nullif(trim(username),''), '') into v_name from profiles where id = new.actor_id;
  end if;
  v_route := case
    when v_kind = 'app_update' then '/settings'
    when v_kind in ('sanction','warning','moderation','moderation_reply') then '/support-center'
    when v_kind = 'collab_invite' then '/collaborations'
    when v_kind like 'community%' then '/communities'
    when v_kind = 'fan_match' then '/fan-matches'
    when v_kind in ('follow_request','story_like') then '/notifications'
    when v_kind = 'following_reel' and new.post_id is not null then '/reels?post=' || new.post_id
    when new.post_id is not null then '/post/' || new.post_id
    when v_kind like '%follow%' and new.actor_id is not null then '/user/' || new.actor_id
    when v_kind similar to '%(match|goal|kickoff|halftime|red_card)%' then '/live-scores'
    else '/notifications' end;
  if v_kind not in ('app_update','sanction','warning','moderation','moderation_reply','system') and v_name <> '' then v_title := v_name; end if;
  v_body := coalesce(nullif(trim(new.message::text),''), 'Yeni bildirimin var');
  if v_hide and v_route = '/live-scores' and v_body ~ '[0-9]+\s*[-–:]\s*[0-9]+' then
    v_body := case when v_kind like '%match_end%' then 'Takımının maçı bitti. Skoru görmek için dokun.' else 'Takımının maçında gelişme var. Skoru görmek için dokun.' end;
  end if;
  v_body := case left(v_body,1) when 'i' then 'İ' when 'ı' then 'I' else upper(left(v_body,1)) end || substr(v_body,2);
  if exists(select 1 from push_outbox o where o.user_id = new.user_id and o.title = v_title and o.body = v_body and coalesce(o.data->>'post_id','') = coalesce(new.post_id::text,'') and o.created_at > now() - interval '90 seconds') then return new; end if;
  insert into push_outbox(user_id, source_table, source_id, title, body, data)
  values (new.user_id, 'notifications', new.id::text, v_title, left(v_body,220),
    jsonb_strip_nulls(jsonb_build_object('type',v_kind,'notification_id',new.id::text,'actor_id',new.actor_id::text,'post_id',new.post_id::text,'route',v_route)))
  on conflict (source_table, source_id, user_id) do nothing;
  return new;
end $$;

create or replace function public.enqueue_direct_message_push() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_name text; v_body text := coalesce(new.body::text,'');
begin
  if new.receiver_id is null or new.sender_id is null or new.receiver_id = new.sender_id or v_body like '::react::%' or v_body like '[BASEBALL_QA_%'
     or not public._push_type_enabled(new.receiver_id, 'dm') then return new; end if;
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

-- Sunucu işlevlerinin ortak anahtarı burada üretilir; hiçbir dosyada yazmaz.
do $$ begin
  if exists(select 1 from pg_namespace where nspname = 'vault') and not exists(select 1 from vault.secrets where name = 'push_webhook_secret') then
    perform vault.create_secret(replace(gen_random_uuid()::text || gen_random_uuid()::text,'-',''), 'push_webhook_secret');
  end if;
end $$;
create or replace function public.check_job_secret(p_secret text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from vault.decrypted_secrets where name = 'push_webhook_secret' and decrypted_secret = p_secret and length(p_secret) > 20)
$$;
revoke all on function public.check_job_secret(text) from public, anon, authenticated;
grant execute on function public.check_job_secret(text) to service_role;

create extension if not exists pg_cron with schema pg_catalog;
do $$ begin
  if not exists(select 1 from pg_extension where extname = 'pg_cron') then return; end if;
  perform cron.schedule('mac-bildirimleri', '* * * * *', $q$
    select net.http_post(
      url := 'https://kzebtlzmpeqglnuevhbe.supabase.co/functions/v1/match-notify',
      headers := jsonb_build_object('Content-Type','application/json','x-baseball-job-secret',(select decrypted_secret from vault.decrypted_secrets where name = 'push_webhook_secret')),
      body := '{}'::jsonb, timeout_milliseconds := 50000)
    where exists(select 1 from public.push_device_tokens where is_active) $q$);
  perform cron.schedule('gecici-kayit-temizligi', '17 3 * * *', $q$
    delete from public.push_outbox where created_at < now() - interval '7 days';
    delete from public.match_notification_runs where started_at < now() - interval '3 days';
    delete from cron.job_run_details where end_time < now() - interval '3 days' $q$);
end $$;
