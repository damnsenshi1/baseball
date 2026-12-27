-- Değişen sorular ve gerçek oyunlar. Soruyu, cevabı ve puanı sunucu belirler.
create table public.quiz_questions(
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('bilgi','sporcu','takim','gundem')),
  question text not null unique check (char_length(question) between 8 and 220),
  answer text not null,
  wrong text[] not null check (cardinality(wrong) = 3 and not answer = any(wrong)),
  expires_at timestamptz,
  created_at timestamptz not null default now()
);
create index quiz_questions_kind on public.quiz_questions(kind, expires_at);
create table public.quiz_rounds(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null,
  question_ids uuid[] not null,
  fresh boolean[] not null,
  at smallint not null default 0,
  score smallint not null default 0,
  fresh_score smallint not null default 0,
  created_at timestamptz not null default now()
);
create index quiz_rounds_user on public.quiz_rounds(user_id, created_at desc);
create table public.quiz_seen(
  user_id uuid not null references auth.users(id) on delete cascade,
  question_id uuid not null references public.quiz_questions(id) on delete cascade,
  seen_at timestamptz not null default now(),
  primary key (user_id, question_id)
);
create table public.game_sessions(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  game text not null check (game in ('penalti','beyzbol','basket','refleks','bilgi')),
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  score int not null default 0,
  bp int not null default 0,
  xp int not null default 0
);
create index game_sessions_board on public.game_sessions(game, finished_at desc) where finished_at is not null;
create index game_sessions_user on public.game_sessions(user_id, finished_at desc);
do $$ declare t text; begin
  foreach t in array array['quiz_questions','quiz_rounds','quiz_seen','game_sessions'] loop
    execute format('alter table public.%I enable row level security', t);
    -- Okuma ve yazma yalnızca aşağıdaki işlevlerle.
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant all on public.%I to service_role', t);
  end loop;
end $$;

-- Puan, deneyim ve seri telefondan değiştirilemez; yalnızca görünüm seçimi yazılır.
revoke insert, update, delete on public.user_game_stats from anon, authenticated;
grant insert(user_id, profile_theme, avatar_frame, team_badge, featured_player_card), update(user_id, profile_theme, avatar_frame, team_badge, featured_player_card) on public.user_game_stats to authenticated;

create or replace function public._tr_day() returns date language sql stable set search_path = public as $$ select (now() at time zone 'Europe/Istanbul')::date $$;

-- Oyunlardan günde en çok 40 puan kazanılır; deneyim sınırsızdır.
create or replace function public._game_reward(p_user uuid, p_session uuid, p_xp int, p_bp int) returns int
language plpgsql security definer set search_path = public as $$
declare v_today int; v_bp int; v_last date;
begin
  insert into user_game_stats(user_id) values(p_user) on conflict(user_id) do nothing;
  select last_active_date into v_last from user_game_stats where user_id = p_user for update;
  select coalesce(sum(bp), 0) into v_today from game_sessions where user_id = p_user and finished_at >= (_tr_day()::timestamp at time zone 'Europe/Istanbul');
  v_bp := least(greatest(p_bp, 0), greatest(40 - v_today, 0));
  update game_sessions set bp = v_bp, xp = p_xp where id = p_session;
  update user_game_stats set xp = xp + p_xp, bp = bp + v_bp, games_played = games_played + 1,
    streak = case when v_last = _tr_day() then greatest(streak, 1) when v_last = _tr_day() - 1 then streak + 1 else 1 end,
    last_active_date = _tr_day(), updated_at = now()
  where user_id = p_user;
  return v_bp;
end $$;
revoke all on function public._game_reward(uuid, uuid, int, int) from public, anon, authenticated;

-- Beş soru. Önce günün soruları, sonra hiç görmediklerin, bitince en eskiden gördüklerin.
create or replace function public.quiz_start(p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); v_ids uuid[]; v_fresh boolean[]; v_round uuid; v_out jsonb;
begin
  if u is null then raise exception 'giris_gerekli' using errcode = '42501'; end if;
  if p_kind not in ('bilgi','sporcu','takim','gundem') then raise exception 'tur_yok' using errcode = '22023'; end if;
  if (select count(*) from quiz_rounds where user_id = u and created_at > now() - interval '1 minute') >= 12 then raise exception 'cok_hizli' using errcode = '54000'; end if;
  with havuz as (
    select q.id, s.seen_at, row_number() over (partition by q.kind = 'gundem' order by (s.seen_at is not null), s.seen_at, random()) as sira, q.kind
    from quiz_questions q left join quiz_seen s on s.question_id = q.id and s.user_id = u
    where (q.expires_at is null or q.expires_at > now()) and (q.kind = p_kind or (p_kind = 'bilgi' and q.kind = 'gundem' and s.seen_at is null))
  ), secilen as (
    select id, seen_at from havuz
    order by (p_kind = 'bilgi' and kind = 'gundem' and sira <= 2) desc, (p_kind = 'bilgi' and kind = 'gundem') asc, (seen_at is not null), seen_at, random() limit 5
  ), karisik as (select id, seen_at is null as yeni from secilen order by random())
  select array_agg(id), array_agg(yeni) into v_ids, v_fresh from karisik;
  if coalesce(cardinality(v_ids), 0) < 3 then return jsonb_build_object('questions', '[]'::jsonb); end if;
  insert into quiz_rounds(user_id, kind, question_ids, fresh) values(u, p_kind, v_ids, v_fresh) returning id into v_round;
  select jsonb_agg(jsonb_build_object('q', q.question, 'fresh', v_fresh[x.i], 'today', q.kind = 'gundem',
    'options', (select jsonb_agg(o order by random()) from unnest(q.wrong || q.answer) o)) order by x.i)
  into v_out from unnest(v_ids) with ordinality x(id, i) join quiz_questions q on q.id = x.id;
  return jsonb_build_object('round', v_round, 'questions', v_out);
end $$;

create or replace function public.quiz_answer(p_round uuid, p_index int, p_choice text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); r quiz_rounds; v_answer text; v_ok boolean; v_n int; v_session uuid; v_bp int := 0; v_xp int := 0;
begin
  select * into r from quiz_rounds where id = p_round and user_id = u for update;
  if r.id is null then raise exception 'tur_yok' using errcode = 'P0002'; end if;
  v_n := cardinality(r.question_ids);
  if p_index <> r.at or r.at >= v_n then raise exception 'sira_yanlis' using errcode = '22023'; end if;
  select answer into v_answer from quiz_questions where id = r.question_ids[p_index + 1];
  v_ok := coalesce(p_choice = v_answer, false);
  -- Soru, tur açıldıktan sonra başka turda görülmüş olabilir; puan bir kez verilir.
  insert into quiz_seen(user_id, question_id) values(u, r.question_ids[p_index + 1]) on conflict do nothing;
  if not found then
    r.fresh[p_index + 1] := false;
    update quiz_seen set seen_at = now() where user_id = u and question_id = r.question_ids[p_index + 1];
  end if;
  update quiz_rounds set at = at + 1, fresh = r.fresh, score = score + v_ok::int, fresh_score = fresh_score + (v_ok and r.fresh[p_index + 1])::int
  where id = r.id returning * into r;
  if r.at < v_n then return jsonb_build_object('correct', v_ok, 'answer', v_answer, 'score', r.score); end if;
  insert into game_sessions(user_id, game, started_at, finished_at, score) values(u, 'bilgi', r.created_at, now(), r.score) returning id into v_session;
  v_xp := r.fresh_score * 8;
  v_bp := _game_reward(u, v_session, v_xp, case when r.fresh_score >= 3 then 5 else 0 end);
  update user_game_stats set quiz_best = greatest(quiz_best, r.score) where user_id = u;
  return jsonb_build_object('correct', v_ok, 'answer', v_answer, 'score', r.score, 'done', true, 'bp', v_bp, 'xp', v_xp, 'fresh', (select count(*) from unnest(r.fresh) f where f));
end $$;

create or replace function public.game_start(p_game text) returns uuid
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); v uuid;
begin
  if u is null then raise exception 'giris_gerekli' using errcode = '42501'; end if;
  if p_game not in ('penalti','beyzbol','basket','refleks') then raise exception 'oyun_yok' using errcode = '22023'; end if;
  delete from game_sessions where user_id = u and finished_at is null and started_at < now() - interval '1 hour';
  if (select count(*) from game_sessions where user_id = u and started_at > now() - interval '1 minute') >= 20 then raise exception 'cok_hizli' using errcode = '54000'; end if;
  insert into game_sessions(user_id, game) values(u, p_game) returning id into v;
  return v;
end $$;

-- Skor, geçen süreye sığmıyorsa kabul edilmez. Reflekste skor milisaniyedir, küçük olan iyidir.
create or replace function public.game_finish(p_session uuid, p_score int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); s game_sessions; v_sec numeric; v_bp int; v_xp int; v_old int; v_ok boolean;
begin
  select * into s from game_sessions where id = p_session and user_id = u and finished_at is null for update;
  if s.id is null then raise exception 'oyun_yok' using errcode = 'P0002'; end if;
  v_sec := extract(epoch from now() - s.started_at);
  v_ok := case s.game
    when 'penalti' then p_score between 0 and 200 and v_sec >= p_score * 1.2
    when 'beyzbol' then p_score between 0 and 48 and v_sec >= p_score * 0.4
    when 'basket' then p_score between 0 and 150 and v_sec >= 40
    else p_score between 100 and 5000 and v_sec >= 1 end;
  if not v_ok then raise exception 'skor_gecersiz' using errcode = '22023'; end if;
  if s.game = 'refleks' then
    v_xp := case when p_score < 250 then 20 when p_score < 350 then 12 else 6 end;
    v_bp := case when p_score < 300 then 3 else 1 end;
    select min(score) into v_old from game_sessions where user_id = u and game = s.game and finished_at is not null;
    select case when best_reaction_ms > 0 then least(best_reaction_ms, coalesce(v_old, best_reaction_ms)) else v_old end into v_old from user_game_stats where user_id = u;
  else
    v_xp := least(p_score * case s.game when 'basket' then 1 when 'beyzbol' then 2 else 3 end, 60);
    v_bp := case when p_score >= case s.game when 'penalti' then 10 when 'beyzbol' then 18 else 40 end then 5
                 when p_score >= case s.game when 'penalti' then 5 when 'beyzbol' then 9 else 20 end then 3
                 when p_score > 0 then 1 else 0 end;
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

-- Haftanın sıralaması (pazartesi başlar). Engellenen ve dondurulan hesap görünmez.
create or replace function public.game_board(p_game text, p_friends boolean default false) returns table(place bigint, user_id uuid, name text, avatar text, score int, is_me boolean)
language sql stable security definer set search_path = public as $$
  with hafta as (
    select g.user_id, case when p_game = 'refleks' then min(g.score) else max(g.score) end as s, min(g.finished_at) as ilk
    from game_sessions g where g.game = p_game and g.finished_at >= (date_trunc('week', now() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul')
      and (not p_friends or g.user_id = auth.uid() or exists(select 1 from follows f where f.follower_id = auth.uid() and f.following_id = g.user_id))
    group by g.user_id
  ), sirali as (
    select row_number() over (order by case when p_game = 'refleks' then h.s else -h.s end, h.ilk) as yer, h.user_id as kim, h.s, coalesce(nullif(trim(p.display_name),''), p.username, 'Üye') as ad, coalesce(p.avatar_url,'') as foto
    from hafta h join profiles p on p.id = h.user_id
    where auth.uid() is not null and p.frozen_at is null and not blocked_between(h.user_id, auth.uid()) and (h.s > 0)
  )
  select yer, kim, ad, foto, s, kim = auth.uid() from sirali where yer <= 20 or kim = auth.uid() order by yer
$$;
create or replace function public.my_game_bests() returns table(game text, best int, plays bigint)
language sql stable security definer set search_path = public as $$
  select g.game, case when g.game = 'refleks' then min(g.score) else max(g.score) end, count(*) from game_sessions g where g.user_id = auth.uid() and g.finished_at is not null group by g.game
$$;
do $$ declare f text; begin
  foreach f in array array['quiz_start(text)','quiz_answer(uuid,int,text)','game_start(text)','game_finish(uuid,int)','game_board(text,boolean)','my_game_bests()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- Eski sürümler hâlâ bunu çağırır. Sonuç telefondan geldiği için oyun başına günde üç ödülle sınırlıdır.
create or replace function public.record_game_result(game_name text, score_value integer) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); v_game text; v_session uuid; v_score int; v_n int;
begin
  if u is null then raise exception 'not authenticated'; end if;
  v_game := case game_name when 'quiz' then 'bilgi' when 'reaction' then 'refleks' end;
  if v_game is null then return; end if;
  v_score := case v_game when 'bilgi' then least(greatest(score_value, 0), 5) else least(greatest(score_value, 100), 5000) end;
  select count(*) into v_n from game_sessions where user_id = u and game = v_game and finished_at >= (_tr_day()::timestamp at time zone 'Europe/Istanbul');
  insert into game_sessions(user_id, game, finished_at, score) values(u, v_game, now(), v_score) returning id into v_session;
  if v_game = 'bilgi' then
    perform _game_reward(u, v_session, case when v_n < 3 then v_score * 8 else 0 end, case when v_n < 3 and v_score >= 3 then 5 else 0 end);
    update user_game_stats set quiz_best = greatest(quiz_best, v_score) where user_id = u;
  else
    perform _game_reward(u, v_session, case when v_n >= 3 then 0 when v_score < 250 then 20 when v_score < 350 then 12 else 6 end, case when v_n >= 3 then 0 when v_score < 300 then 3 else 1 end);
    update user_game_stats set best_reaction_ms = case when best_reaction_ms = 0 then v_score else least(best_reaction_ms, v_score) end where user_id = u;
  end if;
end $$;

do $$ begin
  if exists(select 1 from pg_namespace where nspname = 'cron') then
    perform cron.schedule('gunun-sorulari', '40 1,9 * * *', $q$
      select net.http_post(
        url := 'https://kzebtlzmpeqglnuevhbe.supabase.co/functions/v1/gunun-sorulari',
        headers := jsonb_build_object('Content-Type','application/json','x-baseball-job-secret',(select decrypted_secret from vault.decrypted_secrets where name = 'push_webhook_secret')),
        body := '{}'::jsonb, timeout_milliseconds := 50000) $q$);
    perform cron.schedule('oyun-temizligi', '27 3 * * *', $q$
      delete from public.quiz_questions where expires_at < now() - interval '30 days';
      delete from public.quiz_rounds where created_at < now() - interval '30 days';
      delete from public.game_sessions where finished_at is null and started_at < now() - interval '1 day' $q$);
  end if;
end $$;
