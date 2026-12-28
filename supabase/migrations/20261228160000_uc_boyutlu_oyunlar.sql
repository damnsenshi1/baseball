-- Yeni oyunlar (frikik, kaleci), zorluk ve yönetimden aç/kapa.
alter table public.game_sessions drop constraint if exists game_sessions_game_check;
alter table public.game_sessions add constraint game_sessions_game_check check (game in ('penalti','frikik','kaleci','beyzbol','basket','refleks','bilgi'));
-- 1 kolay, 2 orta, 3 zor. Eski sürümler göndermez, boş kalır.
alter table public.game_sessions add column if not exists level smallint check (level between 1 and 3);

create table if not exists public.closed_games(
  game text primary key check (game in ('penalti','frikik','kaleci','beyzbol','basket')),
  closed_at timestamptz not null default now()
);
alter table public.closed_games enable row level security;
revoke all on public.closed_games from public, anon, authenticated;
grant select on public.closed_games to authenticated;
grant all on public.closed_games to service_role;
drop policy if exists closed_games_read on public.closed_games;
create policy closed_games_read on public.closed_games for select to authenticated using (true);

create or replace function public.staff_game_open(p_game text, p_open boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _need_staff(true);
  if p_open then delete from closed_games where game = p_game; else insert into closed_games(game) values(p_game) on conflict do nothing; end if;
  perform _staff_log(case when p_open then 'oyun_acildi' else 'oyun_kapatildi' end, 'game', p_game, '{}'::jsonb);
end $$;
revoke all on function public.staff_game_open(text, boolean) from public, anon;
grant execute on function public.staff_game_open(text, boolean) to authenticated;

drop function if exists public.game_start(text);
create or replace function public.game_start(p_game text, p_level int default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); v uuid;
begin
  if u is null then raise exception 'giris_gerekli' using errcode = '42501'; end if;
  if p_game not in ('penalti','frikik','kaleci','beyzbol','basket','refleks') then raise exception 'oyun_yok' using errcode = '22023'; end if;
  if p_level is not null and p_level not between 1 and 3 then raise exception 'zorluk_yok' using errcode = '22023'; end if;
  if exists(select 1 from closed_games where game = p_game) then raise exception 'oyun_kapali' using errcode = '55000'; end if;
  delete from game_sessions where user_id = u and finished_at is null and started_at < now() - interval '1 hour';
  if (select count(*) from game_sessions where user_id = u and started_at > now() - interval '1 minute') >= 20 then raise exception 'cok_hizli' using errcode = '54000'; end if;
  insert into game_sessions(user_id, game, level) values(u, p_game, p_level) returning id into v;
  return v;
end $$;
revoke all on function public.game_start(text, int) from public, anon;
grant execute on function public.game_start(text, int) to authenticated;

-- Skor, geçen süreye ve zorluğa sığmıyorsa kabul edilmez. Reflekste küçük olan iyidir.
create or replace function public.game_finish(p_session uuid, p_score int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); s game_sessions; v_sec numeric; v_bp int; v_xp int; v_old int; v_ok boolean; v_l int; v_top int; v_mid int; v_k int;
begin
  select * into s from game_sessions where id = p_session and user_id = u and finished_at is null for update;
  if s.id is null then raise exception 'oyun_yok' using errcode = 'P0002'; end if;
  v_sec := extract(epoch from now() - s.started_at);
  v_l := coalesce(s.level, 1);
  v_ok := case s.game
    when 'penalti' then p_score between 0 and 200 * v_l and v_sec >= p_score * 1.2 / v_l
    when 'frikik' then p_score between 0 and 16 * v_l and v_sec >= 14 and v_sec >= p_score * 1.2 / v_l
    when 'kaleci' then p_score between 0 and 400 * v_l and v_sec >= p_score * 1.2 / v_l
    when 'beyzbol' then p_score between 0 and 48 * v_l and v_sec >= p_score * 0.4 / v_l
    when 'basket' then p_score between 0 and 220 * v_l and v_sec >= 40
    else p_score between 100 and 5000 and v_sec >= 1 end;
  if not v_ok then raise exception 'skor_gecersiz' using errcode = '22023'; end if;
  if s.game = 'refleks' then
    v_xp := case when p_score < 250 then 20 when p_score < 350 then 12 else 6 end;
    v_bp := case when p_score < 300 then 3 else 1 end;
    select min(score) into v_old from game_sessions where user_id = u and game = s.game and finished_at is not null;
    select case when best_reaction_ms > 0 then least(best_reaction_ms, coalesce(v_old, best_reaction_ms)) else v_old end into v_old from user_game_stats where user_id = u;
  else
    -- Zorluklu turda skor zorlukla çarpıldığı için beyzbol ve basket eşikleri ortaya göre iki katıdır; kazanç değişmez.
    select x.top, x.mid, x.k into v_top, v_mid, v_k from (values ('penalti', 10, 5, 3), ('frikik', 10, 5, 3), ('kaleci', 30, 15, 1), ('beyzbol', case when s.level is null then 18 else 36 end, case when s.level is null then 9 else 18 end, case when s.level is null then 2 else 1 end), ('basket', case when s.level is null then 40 else 80 end, case when s.level is null then 20 else 40 end, 1)) x(game, top, mid, k) where x.game = s.game;
    v_xp := least(p_score * v_k, 60);
    v_bp := case when p_score >= v_top then 5 when p_score >= v_mid then 3 when p_score > 0 then 1 else 0 end;
    select max(score) into v_old from game_sessions where user_id = u and game = s.game and finished_at is not null;
  end if;
  update game_sessions set finished_at = now(), score = p_score where id = s.id;
  v_bp := _game_reward(u, s.id, v_xp, v_bp);
  if s.game = 'refleks' then
    update user_game_stats set best_reaction_ms = case when best_reaction_ms = 0 then p_score else least(best_reaction_ms, p_score) end where user_id = u;
  end if;
  return jsonb_build_object('bp', v_bp, 'xp', v_xp, 'record', v_old is null or (case when s.game = 'refleks' then p_score < v_old else p_score > v_old end),
    'best', case when s.game = 'refleks' then least(coalesce(v_old, p_score), p_score) else greatest(coalesce(v_old, 0), p_score) end);
end $$;

create or replace function public.staff_scores(p_game text) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform _need_staff(true);
  return coalesce((select jsonb_agg(x) from (
    select s.id, s.score, s.bp, s.level, s.finished_at, round(extract(epoch from s.finished_at - s.started_at))::int as seconds, coalesce(o.display_name, o.username) as name, s.user_id
    from game_sessions s join profiles o on o.id = s.user_id
    where s.game = p_game and s.score > 0 and s.finished_at >= (_week_start()::timestamp at time zone 'Europe/Istanbul')
    order by case when p_game = 'refleks' then s.score else -s.score end, s.finished_at limit 50) x), '[]'::jsonb);
end $$;

-- Ödül bildiriminde yeni oyunların adı.
create or replace function public.pay_weekly_prizes() returns int language plpgsql security definer set search_path = public as $$
declare w date := _week_start() - 7; b timestamptz := (w::timestamp at time zone 'Europe/Istanbul'); e timestamptz := ((w + 7)::timestamp at time zone 'Europe/Istanbul'); r record; v_n int := 0;
begin
  for r in
    with en_iyi as (
      select game, user_id, case when game = 'refleks' then min(score) else max(score) end s, min(finished_at) ilk
      from game_sessions where finished_at >= b and finished_at < e and game <> 'bilgi' and score > 0 group by game, user_id
    ), sirali as (
      select h.*, row_number() over (partition by h.game order by case when h.game = 'refleks' then h.s else -h.s end, h.ilk) yer, count(*) over (partition by h.game) kisi
      from en_iyi h join profiles p on p.id = h.user_id where p.frozen_at is null
    ) select * from sirali where yer <= 3 and kisi >= 5
  loop
    insert into weekly_prizes values(w, r.game, r.yer, r.user_id, r.s, (array[100, 60, 30])[r.yer]) on conflict do nothing;
    if not found then continue; end if;
    v_n := v_n + 1;
    update user_game_stats set bp = bp + (array[100, 60, 30])[r.yer] where user_id = r.user_id;
    insert into notifications(user_id, type, message) values(r.user_id, 'odul',
      format('Haftanın sıralamasında %s oyununda %s. oldun. %s puan kazandın.', case r.game when 'penalti' then 'penaltı' when 'frikik' then 'frikik' when 'kaleci' then 'kaleci' when 'beyzbol' then 'beyzbol' when 'basket' then 'basket' else 'refleks' end, r.yer, (array[100, 60, 30])[r.yer]));
  end loop;
  return v_n;
end $$;
