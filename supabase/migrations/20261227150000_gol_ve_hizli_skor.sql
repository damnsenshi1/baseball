-- Gol bildirimi ve oynanan maçların daha sık taranması.
create or replace function public.enqueue_notification_push() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_name text := ''; v_title text := 'BASEBALL'; v_route text; v_body text; v_kind text := lower(coalesce(new.type::text,'')); v_hide boolean := false;
begin
  if new.user_id is null or (new.actor_id = new.user_id and v_kind not in ('app_update','system')) or v_kind = 'dm' or v_kind like '%message%'
     or not public._push_type_enabled(new.user_id, v_kind) then return new; end if;
  select coalesce(spoiler_mode,false) into v_hide from push_notification_preferences where user_id = new.user_id;
  v_hide := coalesce(v_hide, false);
  if new.actor_id is not null then
    select coalesce(nullif(trim(display_name),''), nullif(trim(username),''), '') into v_name from profiles where id = new.actor_id;
  end if;
  v_route := case
    when v_kind = 'app_update' then '/settings'
    when v_kind = 'support_ticket' then '/moderation'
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
  if v_kind not in ('app_update','sanction','warning','moderation','moderation_reply','system','support_ticket') and v_name <> '' then v_title := v_name; end if;
  v_body := coalesce(nullif(trim(new.message::text),''), 'Yeni bildirimin var');
  if v_hide and v_route = '/live-scores' and v_body ~ '[0-9]+\s*[-–:]\s*[0-9]+' then
    v_body := case when v_kind like '%match_end%' then 'Takımının maçı bitti. Skoru görmek için dokun.' else 'Takımının maçında gelişme var. Skoru görmek için dokun.' end;
  end if;
  -- "Chelsea gol attı: …" başlıkta coşkuyla, "Maç bitti: …" iki satırda gösterilir.
  if v_route = '/live-scores' and not v_hide and position(': ' in v_body) > 0 then
    v_title := split_part(v_body, ': ', 1);
    v_body := substr(v_body, length(v_title) + 3);
    if v_kind = 'goal' and v_title like '% gol attı' then v_title := 'GOOOL! ' || left(v_title, length(v_title) - 9); end if;
  end if;
  v_body := case left(v_body,1) when 'i' then 'İ' when 'ı' then 'I' else upper(left(v_body,1)) end || substr(v_body,2);
  if exists(select 1 from push_outbox o where o.user_id = new.user_id and o.title = v_title and o.body = v_body and coalesce(o.data->>'post_id','') = coalesce(new.post_id::text,'') and o.created_at > now() - interval '90 seconds') then return new; end if;
  insert into push_outbox(user_id, source_table, source_id, title, body, data)
  values (new.user_id, 'notifications', new.id::text, v_title, left(v_body,220),
    jsonb_strip_nulls(jsonb_build_object('type',v_kind,'notification_id',new.id::text,'actor_id',new.actor_id::text,'post_id',new.post_id::text,'route',v_route,'message',case when v_kind = 'goal' and not v_hide then new.message::text end)))
  on conflict (source_table, source_id, user_id) do nothing;
  return new;
end $$;

do $$ begin
  if exists(select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('canli-mac-bildirimleri', '20 seconds', $q$
    select net.http_post(
      url := 'https://kzebtlzmpeqglnuevhbe.supabase.co/functions/v1/match-notify',
      headers := jsonb_build_object('Content-Type','application/json','x-baseball-job-secret',(select decrypted_secret from vault.decrypted_secrets where name = 'push_webhook_secret')),
      body := '{"live":true}'::jsonb, timeout_milliseconds := 15000)
    where exists(select 1 from public.match_notification_state where (phase = 'in' or (phase = 'pre' and start_at <= now())) and checked_at > now() - interval '5 minutes')
      and exists(select 1 from public.push_device_tokens where is_active) $q$);
  end if;
end $$;
