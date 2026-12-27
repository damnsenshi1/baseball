-- Skor kaynaklarında bulunmayan maçlar (ör. Süper Kupa). Herkes görür, yalnızca yönetim yazar.
create table public.extra_matches(
  id uuid primary key default gen_random_uuid(),
  competition text not null check (char_length(competition) between 2 and 60),
  round text not null default '' check (char_length(round) <= 60),
  home text not null check (char_length(home) between 2 and 60),
  away text not null check (char_length(away) between 2 and 60),
  venue text not null default '' check (char_length(venue) <= 100),
  starts_at timestamptz not null,
  phase text not null default 'pre' check (phase in ('pre','h1','ht','h2','et','pen','post','off')),
  phase_at timestamptz not null default now(),
  home_score smallint not null default 0 check (home_score between 0 and 99),
  away_score smallint not null default 0 check (away_score between 0 and 99),
  note text not null default '' check (char_length(note) <= 80),
  updated_at timestamptz not null default now()
);
create index extra_matches_starts on public.extra_matches(starts_at);
alter table public.extra_matches enable row level security;
revoke all on public.extra_matches from public, anon, authenticated;
grant select, insert, update, delete on public.extra_matches to authenticated;
grant all on public.extra_matches to service_role;
create policy extra_matches_read on public.extra_matches for select to authenticated using (true);
create policy extra_matches_staff on public.extra_matches for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy mfa_gate on public.extra_matches as restrictive for all to authenticated using ((select public.mfa_ok())) with check ((select public.mfa_ok()));

-- Dakika, devrenin başladığı andan hesaplanır.
create or replace function public.extra_match_touch() returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  if new.phase <> old.phase then new.phase_at := now(); end if;
  return new;
end $$;
revoke all on function public.extra_match_touch() from public, anon, authenticated;
create trigger extra_match_touch before update on public.extra_matches for each row execute function public.extra_match_touch();

insert into public.extra_matches(competition, round, home, away, venue, starts_at) values
  ('Süper Kupa', 'Yarı final', 'Galatasaray', 'Konyaspor', 'Yeni Adana Stadı, Adana', '2027-01-04 20:30+03'),
  ('Süper Kupa', 'Yarı final', 'Trabzonspor', 'Fenerbahçe', 'Gürsel Aksel Stadı, İzmir', '2027-01-05 20:30+03'),
  ('Süper Kupa', 'Final', 'Galatasaray / Konyaspor', 'Trabzonspor / Fenerbahçe', 'Antalya Stadı, Antalya', '2027-01-09 20:30+03');
