-- Puan ekonomisi ve yeni mağaza. Fiyatı, sahipliği ve ödülü yalnızca sunucu belirler.
create table public.shop_items(
  code text primary key,
  slot text not null check (slot in ('cerceve','kapak','rozet','kart')),
  name text not null,
  description text not null,
  rarity text not null check (rarity in ('standart','nadir','destansi','efsane')),
  price int not null check (price >= 0),
  plus_only boolean not null default false,
  sort int not null default 0,
  active boolean not null default true
);
insert into public.shop_items(code, slot, name, description, rarity, price, plus_only, sort) values
  ('streak_frame','cerceve','Seri Halkası','Üst üste geldiğin günlerin halkası.','standart',150,false,0),
  ('fb_frame','cerceve','Lacivert-Sarı Halka','Tribün atkısı gibi iki renk.','standart',200,false,1),
  ('gs_frame','cerceve','Kırmızı-Sarı Halka','Tribün atkısı gibi iki renk.','standart',200,false,2),
  ('bjk_frame','cerceve','Siyah-Beyaz Halka','Tribün atkısı gibi iki renk.','standart',200,false,3),
  ('bordo_frame','cerceve','Bordo-Mavi Halka','Tribün atkısı gibi iki renk.','standart',200,false,4),
  ('yesil_frame','cerceve','Yeşil-Beyaz Halka','Tribün atkısı gibi iki renk.','standart',200,false,5),
  ('dikis_frame','cerceve','Beyzbol Dikişi','Beyaz deri üstünde kırmızı dikişler.','nadir',450,false,6),
  ('basket_frame','cerceve','Çember','Turuncu çember ve file düğümleri.','nadir',450,false,7),
  ('pist_frame','cerceve','Atletizm Pisti','Kırmızı pist, beyaz kulvar çizgileri.','nadir',500,false,8),
  ('fire_frame','cerceve','Ateş Serisi','Çevresinde yanan alevler.','destansi',950,false,9),
  ('neon_frame','cerceve','Neon','Dönen neon ışığı.','destansi',1000,false,10),
  ('yildirim_frame','cerceve','Yıldırım','Halkanın çevresinde çakan şimşekler.','destansi',1100,false,11),
  ('champ_frame','cerceve','Şampiyon Defnesi','Altın defne yaprakları ve parıltı.','efsane',2000,false,12),
  ('tac_frame','cerceve','Kral Tacı','Altın halka ve taşlı taç.','efsane',2400,false,13),
  ('gece_kosusu_frame','cerceve','Kuyruklu Yıldız','Halkanın çevresinde dönen iz.','destansi',1200,true,14),
  ('pulse_bg','kapak','Enerji Dalgası','Yükselip alçalan çizgiler.','standart',0,false,15),
  ('stadium_lights','kapak','Saha Işıkları','Yeşil saha ve projektörler.','standart',180,false,16),
  ('fb_theme','kapak','Lacivert-Sarı Tribün','Bayraklarla dolu tribün.','standart',250,false,17),
  ('gs_theme','kapak','Kırmızı-Sarı Tribün','Bayraklarla dolu tribün.','standart',250,false,18),
  ('bjk_theme','kapak','Siyah-Beyaz Tribün','Bayraklarla dolu tribün.','standart',250,false,19),
  ('bordo_theme','kapak','Bordo-Mavi Tribün','Bayraklarla dolu tribün.','standart',250,false,20),
  ('elmas_theme','kapak','Beyzbol Elması','Kuş bakışı beyzbol sahası.','nadir',550,false,21),
  ('parke_theme','kapak','Parke','Kuş bakışı basketbol sahası.','nadir',550,false,22),
  ('kort_theme','kapak','Toprak Kort','Kuş bakışı tenis kortu.','nadir',550,false,23),
  ('mac_gecesi_theme','kapak','Maç Gecesi','Dolu tribün ve gece ışıkları.','destansi',1000,false,24),
  ('gun_batimi_theme','kapak','Gün Batımında Saha','Turuncu gökyüzü, uzayan gölgeler.','destansi',1000,false,25),
  ('konfeti_theme','kapak','Kupa Gecesi','Kupa ve yağan konfetiler.','efsane',2200,false,26),
  ('football_badge','rozet','Futbol Rozeti','Adının yanında görünür.','standart',120,false,27),
  ('basketball_badge','rozet','Basketbol Rozeti','Adının yanında görünür.','standart',120,false,28),
  ('beyzbol_badge','rozet','Beyzbol Rozeti','Adının yanında görünür.','standart',120,false,29),
  ('voleybol_badge','rozet','Voleybol Rozeti','Adının yanında görünür.','standart',120,false,30),
  ('fb_badge','rozet','Lacivert-Sarı Arma','Adının yanında görünür.','standart',160,false,31),
  ('gs_badge','rozet','Kırmızı-Sarı Arma','Adının yanında görünür.','standart',160,false,32),
  ('bjk_badge','rozet','Siyah-Beyaz Arma','Adının yanında görünür.','standart',160,false,33),
  ('bordo_badge','rozet','Bordo-Mavi Arma','Adının yanında görünür.','standart',160,false,34),
  ('derby_badge','rozet','Derbi Rozeti','İki renk, tek maç.','nadir',350,false,35),
  ('alev_badge','rozet','Alev Rozeti','Formda olanlara.','nadir',400,false,36),
  ('yildiz_badge','rozet','Altın Yıldız','Tek ama ağır bir yıldız.','destansi',850,false,37),
  ('kupa_badge','rozet','Kupa Rozeti','Vitrinin en üst rafı.','efsane',1800,false,38),
  ('card_keeper_1','kart','Duvar 1','BASEBALL kartına kaleci tasarımı.','nadir',400,false,39),
  ('card_center_12','kart','Pota Altı 12','BASEBALL kartına pivot tasarımı.','nadir',400,false,40),
  ('card_playmaker_8','kart','Oyun Kurucu 8','BASEBALL kartına orta saha tasarımı.','nadir',450,false,41),
  ('card_guard_3','kart','Son Top 3','BASEBALL kartına oyun kurucu tasarımı.','destansi',800,false,42),
  ('card_striker_10','kart','Forvet 10','BASEBALL kartına forvet tasarımı.','destansi',850,false,43),
  ('neon_card','kart','Neon Kart','Koyu zemin, parlayan çizgiler.','destansi',900,false,44),
  ('altin_card','kart','Altın Kart','Işıkta parlayan altın yüzey.','efsane',2000,false,45);
alter table public.shop_items enable row level security;
revoke all on public.shop_items from public, anon, authenticated;
grant all on public.shop_items to service_role;

-- Bugün takılı olan her şey sahibinde kalır; kimsenin görünümü elinden alınmaz.
insert into public.store_inventory_v24_2(user_id, item_code)
  select distinct x.user_id, x.kod from (
    select user_id, unnest(array[avatar_frame, profile_theme, team_badge, featured_player_card]) kod from public.user_game_stats
    union all select id, unnest(array[avatar_frame, profile_theme, team_badge, featured_player_card]) from public.profiles
  ) x join public.shop_items i on i.code = x.kod where i.price > 0
  on conflict do nothing;

create or replace function public._week_start() returns date language sql stable set search_path = public as $$ select date_trunc('week', now() at time zone 'Europe/Istanbul')::date $$;

-- Haftanın vitrini: her hafta değişen dört ürün, dörtte bir indirimli.
create or replace function public._shop_deals() returns setof text language sql stable security definer set search_path = public as $$
  select code from (
    select code, row_number() over (partition by slot order by md5(code || _week_start()::text)) as n from shop_items where active and not plus_only and price >= 300
  ) x where n = 1
$$;
create or replace function public._shop_price(p_code text) returns int language sql stable security definer set search_path = public as $$
  select case when price >= 300 and code in (select _shop_deals()) then (price * 3 / 4) / 10 * 10 else price end from shop_items where code = p_code
$$;
create or replace function public._owns_item(p_user uuid, p_code text) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from shop_items where code = p_code and price = 0 and not plus_only)
    or exists(select 1 from store_inventory_v24_2 where user_id = p_user and item_code = p_code)
$$;

create or replace function public.shop() returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'bp', coalesce((select bp from user_game_stats where user_id = auth.uid()), 0),
    'ends_at', ((_week_start() + 7)::timestamp at time zone 'Europe/Istanbul'),
    'items', (select jsonb_agg(jsonb_build_object('code', i.code, 'slot', i.slot, 'name', i.name, 'desc', i.description, 'rarity', i.rarity, 'price', _shop_price(i.code), 'full', i.price,
        'deal', _shop_price(i.code) < i.price, 'plus', i.plus_only, 'owned', _owns_item(auth.uid(), i.code)) order by i.sort)
      from shop_items i where (i.active or _owns_item(auth.uid(), i.code))
        and (not i.plus_only or _owns_item(auth.uid(), i.code) or is_plus(auth.uid()) or (select plus_on from monetization)))
  ) where auth.uid() is not null
$$;

-- Ekranda görünen fiyatla satılır; fiyat değiştiyse önce yeni fiyat gösterilir.
create or replace function public.shop_buy(p_code text, p_price int) returns jsonb language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); i shop_items; v_price int; v_bp int;
begin
  if u is null or not mfa_ok() then raise exception 'giris_gerekli' using errcode = '42501'; end if;
  select * into i from shop_items where code = p_code and active;
  if i.code is null then raise exception 'urun_yok' using errcode = 'P0002'; end if;
  if i.plus_only and not is_plus(u) then raise exception 'plus_gerekli' using errcode = '42501'; end if;
  v_price := _shop_price(p_code);
  if v_price is distinct from p_price then raise exception 'fiyat_degisti' using errcode = '40001'; end if;
  insert into user_game_stats(user_id) values(u) on conflict(user_id) do nothing;
  select bp into v_bp from user_game_stats where user_id = u for update;
  if _owns_item(u, p_code) then return jsonb_build_object('ok', true, 'already', true, 'bp', v_bp); end if;
  if v_bp < v_price then raise exception 'puan_yetersiz' using errcode = '23514'; end if;
  update user_game_stats set bp = bp - v_price where user_id = u returning bp into v_bp;
  insert into store_inventory_v24_2(user_id, item_code) values(u, p_code);
  return jsonb_build_object('ok', true, 'already', false, 'bp', v_bp);
end $$;

-- Takma / çıkarma. Boş kod yuvayı ilk haline döndürür.
create or replace function public.shop_wear(p_slot text, p_code text) returns void language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); v text := coalesce(p_code, '');
begin
  if u is null or not mfa_ok() then raise exception 'giris_gerekli' using errcode = '42501'; end if;
  if p_slot not in ('cerceve','kapak','rozet','kart') then raise exception 'yuva_yok' using errcode = '22023'; end if;
  if v <> '' and not exists(select 1 from shop_items where code = v and slot = p_slot) then raise exception 'urun_yok' using errcode = 'P0002'; end if;
  if v <> '' and not _owns_item(u, v) then raise exception 'sahip_degil' using errcode = '42501'; end if;
  insert into user_game_stats(user_id) values(u) on conflict(user_id) do nothing;
  if p_slot = 'cerceve' then
    v := coalesce(nullif(v, ''), 'classic');
    update user_game_stats set avatar_frame = v where user_id = u; update profiles set avatar_frame = v where id = u;
  elsif p_slot = 'kapak' then
    v := coalesce(nullif(v, ''), 'night_stand');
    update user_game_stats set profile_theme = v where user_id = u; update profiles set profile_theme = v where id = u;
  elsif p_slot = 'rozet' then
    update user_game_stats set team_badge = v where user_id = u; update profiles set team_badge = v where id = u;
  else
    update user_game_stats set featured_player_card = v where user_id = u; update profiles set featured_player_card = v where id = u;
  end if;
end $$;

-- Eski yoldan doğrudan yazılsa da sahip olunmayan ürün takılamaz.
create or replace function public.guard_wear() returns trigger language plpgsql set search_path = public as $$
declare o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}'::jsonb end; n jsonb := to_jsonb(new); k text; v text; u uuid;
begin
  if current_user not in ('authenticated','anon') then return new; end if;
  u := coalesce(n->>'user_id', n->>'id')::uuid;
  foreach k in array array['avatar_frame','profile_theme','team_badge','featured_player_card'] loop
    v := coalesce(n->>k, '');
    if v is distinct from coalesce(o->>k, '') and v not in ('','classic','default','Klasik','night_stand','Mor Gece','baseball') and not _owns_item(u, v) then
      raise exception 'sahip_degil' using errcode = '42501';
    end if;
  end loop;
  return new;
end $$;
create trigger guard_wear before insert or update on public.profiles for each row execute function public.guard_wear();
create trigger guard_wear before insert or update on public.user_game_stats for each row execute function public.guard_wear();

-- Eski sürümün satın alma yolu kapanır: ekranında eski fiyat yazar.
create or replace function public.purchase_store_item_code(p_item_code text) returns jsonb language plpgsql security definer set search_path = public as $$
begin raise exception 'Mağaza yenilendi. Uygulamayı güncelle.' using errcode = 'P0001'; end $$;
create or replace function public.purchase_store_item(item_id text) returns void language plpgsql security definer set search_path = public as $$
begin raise exception 'Mağaza yenilendi. Uygulamayı güncelle.' using errcode = 'P0001'; end $$;

-- Görevler: günlükler her gün, haftalıklar haftada bir. İlerlemeyi sunucu sayar.
create or replace function public._missions(p_user uuid) returns table(id text, title text, weekly boolean, now_count int, goal int, reward int) language sql stable security definer set search_path = public as $$
  with s as (select (_tr_day()::timestamp at time zone 'Europe/Istanbul') gun, (_week_start()::timestamp at time zone 'Europe/Istanbul') hafta),
  o as (select count(*) filter (where finished_at >= s.gun)::int g, count(*)::int h, coalesce(max(score) filter (where game = 'bilgi' and finished_at >= s.gun), 0)::int q
        from game_sessions, s where user_id = p_user and finished_at >= s.hafta)
  select * from (values
    ('daily_login', 'Bugün uygulamaya gir', false, 1, 1, 5),
    ('daily_game', 'Bir oyun oyna', false, (select g from o), 1, 5),
    ('daily_quiz', 'Bir soru turunda 3 doğru yap', false, (select q from o), 3, 10),
    ('weekly_games', '10 oyun oyna', true, (select h from o), 10, 40),
    ('streak_3', '3 gün üst üste gel', true, (select coalesce(max(streak), 0)::int from user_game_stats where user_id = p_user and last_active_date >= _tr_day() - 1), 3, 25),
    ('social_post', '3 gönderi paylaş', true, (select count(*)::int from posts, s where user_id = p_user and created_at >= s.hafta), 3, 30),
    ('social_comment', '3 yorum yap', true, (select count(*)::int from comments, s where user_id = p_user and created_at >= s.hafta), 3, 15),
    ('social_like', '5 gönderi beğen', true, (select count(*)::int from post_likes, s where user_id = p_user and created_at >= s.hafta), 5, 10),
    ('social_poll', '2 ankete oy ver', true, (select count(*)::int from post_poll_votes, s where user_id = p_user and created_at >= s.hafta), 2, 10),
    ('social_follow', '2 kişiyi takip et', true, (select count(*)::int from follows, s where follower_id = p_user and created_at >= s.hafta), 2, 10),
    ('social_match', 'Tanış bölümünde 3 kişiye bak', true, (select count(*)::int from fan_match_actions, s where user_id = p_user and created_at >= s.hafta), 3, 10)
  ) m
$$;
create or replace function public._mission_taken(p_user uuid, p_id text, p_weekly boolean) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from mission_claims where user_id = p_user and mission_id = p_id and claim_day >= case when p_weekly then _week_start() else _tr_day() end)
$$;
create or replace function public.my_missions() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'title', m.title, 'weekly', m.weekly, 'now', m.now_count, 'goal', m.goal, 'reward', m.reward, 'taken', _mission_taken(auth.uid(), m.id, m.weekly))), '[]'::jsonb)
  from _missions(auth.uid()) m where auth.uid() is not null
$$;
create or replace function public.claim_missions(p_ids text[]) returns int language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); m record; v_total int := 0;
begin
  if u is null then raise exception 'giris_gerekli' using errcode = '42501'; end if;
  insert into user_game_stats(user_id) values(u) on conflict(user_id) do nothing;
  perform 1 from user_game_stats where user_id = u for update;
  for m in select * from _missions(u) x where x.id = any(p_ids) and x.now_count >= x.goal loop
    if _mission_taken(u, m.id, m.weekly) then continue; end if;
    insert into mission_claims(user_id, mission_id, claim_day) values(u, m.id, _tr_day()) on conflict do nothing;
    if found then v_total := v_total + m.reward; end if;
  end loop;
  update user_game_stats set bp = bp + v_total, xp = xp + v_total * 2, updated_at = now() where user_id = u and v_total > 0;
  return v_total;
end $$;
create or replace function public.claim_mission_reward(mission_id text) returns void language plpgsql security definer set search_path = public as $$
begin if claim_missions(array[mission_id]) = 0 then raise exception 'Mission not completed'; end if; end $$;

-- Paylaşım ödülü günde 3 gönderi ve 5 yorumla sınırlı; fazlası yalnızca deneyim getirir.
create or replace function public.award_activity(activity text, event_key text) returns void
language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_variable
declare u uuid := auth.uid(); vx int := 0; vb int := 0; ref text := split_part(event_key, ':', 2); ok boolean := false; v_max int := 0; v_n int; v_act text := activity; v_key text := event_key;
begin
  if u is null or split_part(v_key, ':', 1) is distinct from v_act then return; end if;
  if v_act = 'post' then vx := 20; vb := 5; v_max := 3; ok := exists(select 1 from posts p where p.id::text = ref and p.user_id = u);
  elsif v_act = 'comment' then vx := 8; vb := 2; v_max := 5; ok := exists(select 1 from comments c where c.id::text = ref and c.user_id = u);
  elsif v_act = 'like' then vx := 2; ok := exists(select 1 from post_likes l where l.post_id::text = ref and l.user_id = u);
  else return; end if;
  if not ok then return; end if;
  insert into user_game_stats(user_id) values(u) on conflict(user_id) do nothing;
  perform 1 from user_game_stats where user_id = u for update;
  select count(*) into v_n from user_activity_rewards r where r.user_id = u and r.activity = v_act and r.bp_awarded > 0 and r.created_at >= (_tr_day()::timestamp at time zone 'Europe/Istanbul');
  if v_n >= v_max then vb := 0; end if;
  insert into user_activity_rewards(user_id, event_key, activity, xp_awarded, bp_awarded) values(u, v_key, v_act, vx, vb) on conflict do nothing;
  if not found then return; end if;
  update user_game_stats s set xp = s.xp + vx, bp = s.bp + vb,
    streak = case when s.last_active_date = _tr_day() then greatest(s.streak, 1) when s.last_active_date = _tr_day() - 1 then s.streak + 1 else 1 end,
    last_active_date = _tr_day(), updated_at = now()
  where s.user_id = u;
end $$;

-- Haftanın ilk üçü. En az beş kişi oynadıysa verilir ki tek başına oynayan puan toplamasın.
create table public.weekly_prizes(
  week date not null, game text not null, place smallint not null, user_id uuid not null references auth.users(id) on delete cascade, score int not null, bp int not null,
  primary key (week, game, place)
);
create index weekly_prizes_user on public.weekly_prizes(user_id);
alter table public.weekly_prizes enable row level security;
revoke all on public.weekly_prizes from public, anon, authenticated;
grant all on public.weekly_prizes to service_role;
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
      format('Haftanın sıralamasında %s oyununda %s. oldun. %s puan kazandın.', case r.game when 'penalti' then 'penaltı' when 'beyzbol' then 'beyzbol' when 'basket' then 'basket' else 'refleks' end, r.yer, (array[100, 60, 30])[r.yer]));
  end loop;
  return v_n;
end $$;

do $$ declare f text; begin
  foreach f in array array['_week_start()','_shop_deals()','_shop_price(text)','_owns_item(uuid,text)','_missions(uuid)','_mission_taken(uuid,text,boolean)','pay_weekly_prizes()','guard_wear()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  -- Koruma tetikleyicisi üyenin yetkisiyle çalışır.
  grant execute on function public._owns_item(uuid, text) to authenticated;
  foreach f in array array['shop()','shop_buy(text,int)','shop_wear(text,text)','my_missions()','claim_missions(text[])'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  if exists(select 1 from pg_namespace where nspname = 'cron') then
    perform cron.schedule('haftanin-odulleri', '5 21 * * 0', 'select public.pay_weekly_prizes()');
  end if;
end $$;
