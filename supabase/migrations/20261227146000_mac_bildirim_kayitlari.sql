-- match-notify işlevinin kullandığı kayıtlar; eski projede elle kurulduğu için şemada yoktu.
create table if not exists public.match_notification_state (
  event_id text primary key, sport text not null, league text not null, home_name text not null, away_name text not null,
  home_score integer not null default 0, away_score integer not null default 0, phase text not null default 'pre', status_text text,
  start_at timestamptz, red_card_keys text[] not null default '{}', checked_at timestamptz not null default now());
create table if not exists public.match_notification_deliveries (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
  event_id text not null, notification_type text not null, dedupe_key text not null, created_at timestamptz not null default now(),
  unique (user_id, event_id, dedupe_key));
create table if not exists public.match_notification_runs (
  id uuid primary key default gen_random_uuid(), started_at timestamptz not null default now(), finished_at timestamptz, status text not null default 'running',
  competitions_checked integer, events_seen integer, favorite_matches_seen integer, notifications_created integer, details jsonb, error text);
create index if not exists match_runs_started on public.match_notification_runs (started_at);
-- Yalnızca sunucu kullanır.
alter table public.match_notification_state enable row level security;
alter table public.match_notification_deliveries enable row level security;
alter table public.match_notification_runs enable row level security;
revoke all on public.match_notification_state, public.match_notification_deliveries, public.match_notification_runs from anon, authenticated;
grant all on public.match_notification_state, public.match_notification_deliveries, public.match_notification_runs to service_role;
do $$ begin
  if exists(select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('gecici-kayit-temizligi', '17 3 * * *', $q$
      delete from public.push_outbox where created_at < now() - interval '7 days';
      delete from public.match_notification_runs where started_at < now() - interval '3 days';
      delete from public.match_notification_deliveries where created_at < now() - interval '14 days';
      delete from public.match_notification_state where checked_at < now() - interval '14 days';
      delete from cron.job_run_details where end_time < now() - interval '3 days' $q$);
  end if;
end $$;
