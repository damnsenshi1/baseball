-- Giriş yapamayan kişi de destek yazabilir; saatte sınırlı sayıda kabul edilir.
create or replace function public.guest_support(p_contact text, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare v_contact text := lower(btrim(coalesce(p_contact,''))); v_body text := btrim(coalesce(p_body,''));
begin
  if length(v_contact) not between 3 and 120 or length(v_body) not between 5 and 1000 then raise exception 'eksik_bilgi'; end if;
  perform pg_advisory_xact_lock(4611001);
  if (select count(*) from support_tickets where user_id is null and created_at > now() - interval '1 hour') >= 30
     or (select count(*) from support_tickets where user_id is null and subject = 'Giriş desteği: ' || v_contact and created_at > now() - interval '1 hour') >= 3 then
    raise exception 'cok_fazla_istek';
  end if;
  insert into support_tickets(user_id, category, subject, body) values (null, 'Giriş', 'Giriş desteği: ' || v_contact, v_body);
end $$;
revoke all on function public.guest_support(text, text) from public;
grant execute on function public.guest_support(text, text) to anon, authenticated;

-- Her yeni destek mesajı uygulama sahibine bildirilir.
create or replace function public.notify_support_ticket() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into notifications(user_id, actor_id, type, message)
  select p.id, null, 'support_ticket', 'Yeni destek mesajı. ' || left(new.subject, 120)
  from profiles p where p.app_role = 'owner' and p.id is distinct from new.user_id;
  return new;
end $$;
revoke all on function public.notify_support_ticket() from public, anon, authenticated;
drop trigger if exists trg_notify_support_ticket on public.support_tickets;
create trigger trg_notify_support_ticket after insert on public.support_tickets for each row execute function public.notify_support_ticket();

-- Kurucu yazısı yalnızca uygulama sahibinde görünür; yeni üyelere verilmez.
drop trigger if exists trg_award_founding_fan on auth.users;
create or replace function public.my_founding_fan() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('founder', exists(select 1 from profiles where id = auth.uid() and app_role = 'owner'));
$$;

-- Yönetimdeki test paneli için sunucu durumu. Yalnızca uygulama sahibi okur.
create or replace function public.qa_server_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_owner() then raise exception 'yetki_yok'; end if;
  return jsonb_build_object(
    'last_run', (select max(started_at) from match_notification_runs where status = 'ok'),
    'last_error', (select left(error, 200) from match_notification_runs where status = 'error' and started_at > now() - interval '1 hour' order by started_at desc limit 1),
    'live', (select count(*) from match_notification_state where phase = 'in' and checked_at > now() - interval '5 minutes'),
    'live_checked', (select max(checked_at) from match_notification_state where phase = 'in'),
    'pending', (select count(*) from push_outbox where sent_at is null and created_at < now() - interval '3 minutes' and created_at > now() - interval '45 minutes'),
    'sent_day', (select count(*) from push_outbox where sent_at > now() - interval '1 day'),
    'devices', (select count(*) from push_device_tokens where is_active and user_id = auth.uid()));
end $$;
revoke all on function public.qa_server_status() from public, anon;
grant execute on function public.qa_server_status() to authenticated;

-- Beş saniye sonra sahibine deneme gol bildirimi; uygulamadan çıkıp görebilsin diye bekler.
create or replace function public.qa_goal_push() returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_owner() then raise exception 'yetki_yok'; end if;
  perform pg_sleep(5);
  insert into notifications(user_id, actor_id, type, message) values (auth.uid(), null, 'goal', 'Deneme FK gol attı: Deneme FK 1–0 Rakip SK, ' || (1 + floor(random() * 89))::int || '. dakika');
end $$;
revoke all on function public.qa_goal_push() from public, anon;
grant execute on function public.qa_goal_push() to authenticated;
