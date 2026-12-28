-- Deneme reklamı: yalnızca yönetime görünür, günlük gösterim sınırına takılmaz.
alter table public.sponsors add column if not exists trial boolean not null default false;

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
        where s.active and _tr_day() between s.starts_on and s.ends_on and (s.trial or coalesce(t.views, 0) < 6)
          and (not s.trial or is_admin())
          and not exists(select 1 from sponsor_hidden h where h.sponsor_id = s.id and h.user_id = auth.uid())
        order by coalesce(t.views, 0), random() limit 12
      ) x), '[]'::jsonb) end)
  from monetization m
$$;

-- Hediye verilen Plus'lar; yönetim kimde olduğunu görür.
create or replace function public.staff_plus_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() or not mfa_ok() then raise exception 'yetki_yok' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.user_id, 'name', coalesce(nullif(trim(o.display_name), ''), o.username), 'until', p.until, 'source', p.source) order by p.until)
    from plus_members p join profiles o on o.id = p.user_id where p.until > now()), '[]'::jsonb);
end $$;
revoke all on function public.staff_plus_list() from public, anon;
grant execute on function public.staff_plus_list() to authenticated;

-- Görünen adını yazmamış üyenin kullanıcı adı çıksın.
create or replace function public.staff_scores(p_game text) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform _need_staff(true);
  return coalesce((select jsonb_agg(x) from (
    select s.id, s.score, s.bp, s.level, s.finished_at, round(extract(epoch from s.finished_at - s.started_at))::int as seconds, coalesce(nullif(trim(o.display_name), ''), o.username) as name, s.user_id
    from game_sessions s join profiles o on o.id = s.user_id
    where s.game = p_game and s.score > 0 and s.finished_at >= (_week_start()::timestamp at time zone 'Europe/Istanbul')
    order by case when p_game = 'refleks' then s.score else -s.score end, s.finished_at limit 50) x), '[]'::jsonb);
end $$;
