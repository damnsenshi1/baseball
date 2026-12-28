-- Kazanç altyapısı: sponsorlu paylaşımlar ve Plus. İkisi de kapalı başlar, Yönetim'den açılır.
create table public.monetization(
  id boolean primary key default true check (id),
  sponsors_on boolean not null default false,
  sponsor_every smallint not null default 8 check (sponsor_every between 5 and 30),
  plus_on boolean not null default false,
  updated_at timestamptz not null default now()
);
insert into public.monetization default values;

create table public.sponsors(
  id uuid primary key default gen_random_uuid(),
  advertiser text not null check (char_length(advertiser) between 2 and 60),
  body text not null check (char_length(body) between 2 and 280),
  image_url text not null default '' check (image_url = '' or image_url ~ '^https://'),
  button text not null default 'İncele' check (char_length(button) between 2 and 24),
  target text not null check (char_length(target) <= 500 and target ~* '^(https://[^[:space:]]+|tel:\+?[0-9]{7,15})$'),
  places text[] not null default '{akis}' check (cardinality(places) > 0 and places <@ array['akis','video','oyun']),
  starts_on date not null default current_date,
  ends_on date not null,
  active boolean not null default true,
  note text not null default '' check (char_length(note) <= 300),
  created_at timestamptz not null default now(),
  check (ends_on >= starts_on)
);
-- Günlük toplamlar kalıcıdır; kişi bazlı kayıt yalnızca tekrar saymamak içindir ve silinir.
create table public.sponsor_days(
  sponsor_id uuid not null references public.sponsors(id) on delete cascade,
  day date not null,
  views int not null default 0,
  people int not null default 0,
  clicks int not null default 0,
  hides int not null default 0,
  primary key (sponsor_id, day)
);
create table public.sponsor_touches(
  sponsor_id uuid not null references public.sponsors(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  day date not null,
  views smallint not null default 0,
  clicks smallint not null default 0,
  last_view timestamptz,
  primary key (sponsor_id, user_id, day)
);
create index sponsor_touches_user on public.sponsor_touches(user_id);
create table public.sponsor_hidden(
  sponsor_id uuid not null references public.sponsors(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  primary key (sponsor_id, user_id)
);
create index sponsor_hidden_user on public.sponsor_hidden(user_id);
create table public.plus_members(
  user_id uuid primary key references auth.users(id) on delete cascade,
  until timestamptz not null,
  source text not null default 'hediye' check (source in ('hediye','play')),
  updated_at timestamptz not null default now()
);

do $$ declare t text; begin
  foreach t in array array['monetization','sponsors','sponsor_days','sponsor_touches','sponsor_hidden','plus_members'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant all on public.%I to service_role', t);
  end loop;
end $$;
-- Reklamverenle anlaşma notu yalnızca yönetime açıktır; üyeler ilanı işlevle alır.
grant select, update on public.monetization to authenticated;
grant select, insert, update, delete on public.sponsors to authenticated;
grant select on public.plus_members to authenticated;
create policy monetization_admin on public.monetization for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy sponsors_admin on public.sponsors for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy plus_own on public.plus_members for select to authenticated using (user_id = (select auth.uid()) or (select public.is_admin()));
create policy mfa_gate on public.monetization as restrictive for all to authenticated using ((select public.mfa_ok())) with check ((select public.mfa_ok()));
create policy mfa_gate on public.sponsors as restrictive for all to authenticated using ((select public.mfa_ok())) with check ((select public.mfa_ok()));
create policy mfa_gate on public.plus_members as restrictive for all to authenticated using ((select public.mfa_ok())) with check ((select public.mfa_ok()));

create or replace function public.is_plus(p_user uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from plus_members where user_id = p_user and until > now())
$$;

-- Telefonun ihtiyacı olan her şey tek çağrıda.
create or replace function public.my_monetization() returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'plus', is_plus(auth.uid()),
    'plus_until', (select until from plus_members where user_id = auth.uid() and until > now()),
    'plus_on', m.plus_on,
    'every', m.sponsor_every,
    'sponsors', case when not m.sponsors_on or auth.uid() is null or is_plus(auth.uid()) then '[]'::jsonb else coalesce((
      select jsonb_agg(jsonb_build_object('id', x.id, 'advertiser', x.advertiser, 'body', x.body, 'image', x.image_url, 'button', x.button, 'target', x.target, 'places', x.places))
      from (
        select s.* from sponsors s
        left join sponsor_touches t on t.sponsor_id = s.id and t.user_id = auth.uid() and t.day = _tr_day()
        where s.active and _tr_day() between s.starts_on and s.ends_on and coalesce(t.views, 0) < 6
          and not exists(select 1 from sponsor_hidden h where h.sponsor_id = s.id and h.user_id = auth.uid())
        order by coalesce(t.views, 0), random() limit 12
      ) x), '[]'::jsonb) end)
  from monetization m
$$;

-- Aynı kişi beş dakikada bir görüntülenme, günde bir tıklama sayılır.
create or replace function public.sponsor_event(p_id uuid, p_kind text) returns void language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); d date := _tr_day(); t sponsor_touches; v_new boolean;
begin
  if u is null or p_kind not in ('view','click','hide') then raise exception 'gecersiz' using errcode = '22023'; end if;
  if not exists(select 1 from sponsors s, monetization m where s.id = p_id and s.active and m.sponsors_on and d between s.starts_on and s.ends_on) then return; end if;
  if p_kind = 'hide' then
    insert into sponsor_hidden values(p_id, u) on conflict do nothing;
    if found then insert into sponsor_days(sponsor_id, day, hides) values(p_id, d, 1) on conflict(sponsor_id, day) do update set hides = sponsor_days.hides + 1; end if;
    return;
  end if;
  insert into sponsor_touches(sponsor_id, user_id, day) values(p_id, u, d) on conflict do nothing;
  v_new := found;
  select * into t from sponsor_touches where sponsor_id = p_id and user_id = u and day = d for update;
  if p_kind = 'view' and (t.last_view is null or t.last_view < now() - interval '5 minutes') and t.views < 50 then
    update sponsor_touches set views = views + 1, last_view = now() where sponsor_id = p_id and user_id = u and day = d;
    insert into sponsor_days(sponsor_id, day, views, people) values(p_id, d, 1, v_new::int)
      on conflict(sponsor_id, day) do update set views = sponsor_days.views + 1, people = sponsor_days.people + excluded.people;
  elsif p_kind = 'click' and t.clicks = 0 then
    update sponsor_touches set clicks = 1 where sponsor_id = p_id and user_id = u and day = d;
    insert into sponsor_days(sponsor_id, day, people, clicks) values(p_id, d, v_new::int, 1)
      on conflict(sponsor_id, day) do update set clicks = sponsor_days.clicks + 1, people = sponsor_days.people + excluded.people;
  end if;
end $$;

create or replace function public.sponsor_report() returns table(sponsor_id uuid, views bigint, people bigint, clicks bigint, hides bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() or not mfa_ok() then raise exception 'yetki_yok' using errcode = '42501'; end if;
  return query select d.sponsor_id, sum(d.views), sum(d.people), sum(d.clicks), sum(d.hides) from sponsor_days d group by d.sponsor_id;
end $$;

-- Hediye Plus yalnızca kurucudan. Satın alma, Google Play doğrulaması eklenince ayrı işlevle gelecek.
create or replace function public.gift_plus(p_user uuid, p_days int) returns timestamptz language plpgsql security definer set search_path = public as $$
declare v timestamptz;
begin
  if not mfa_ok() or coalesce((select app_role from profiles where id = auth.uid()), '') <> 'owner' then raise exception 'yetki_yok' using errcode = '42501'; end if;
  if p_days = 0 then delete from plus_members where user_id = p_user and source = 'hediye'; return null; end if;
  if p_days not between 1 and 366 then raise exception 'gun_gecersiz' using errcode = '22023'; end if;
  insert into plus_members(user_id, until) values(p_user, now() + make_interval(days => p_days))
    on conflict(user_id) do update set until = greatest(plus_members.until, now()) + make_interval(days => p_days), updated_at = now()
    returning until into v;
  return v;
end $$;
do $$ declare f text; begin
  foreach f in array array['is_plus(uuid)','my_monetization()','sponsor_event(uuid,text)','sponsor_report()','gift_plus(uuid,int)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  if exists(select 1 from pg_namespace where nspname = 'cron') then
    perform cron.schedule('sponsor-temizligi', '37 3 * * *', $q$ delete from public.sponsor_touches where day < current_date - 30 $q$);
  end if;
end $$;
