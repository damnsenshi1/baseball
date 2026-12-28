-- Şarkılar: başlangıç yeri, sanatçı, lisans ve kaynak bağlantısı içerikle birlikte saklanır.
alter table public.posts add column if not exists audio_meta jsonb check (audio_meta is null or (jsonb_typeof(audio_meta) = 'object' and pg_column_size(audio_meta) < 2500));
alter table public.stories add column if not exists audio_meta jsonb check (audio_meta is null or (jsonb_typeof(audio_meta) = 'object' and pg_column_size(audio_meta) < 2500));

create table public.music_blocks(
  audio_url text primary key check (char_length(audio_url) between 8 and 800),
  title text not null default '',
  blocked_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
alter table public.music_blocks enable row level security;
revoke all on public.music_blocks from public, anon, authenticated;
grant all on public.music_blocks to service_role;

-- Öne çıkan şarkılar yalnızca yönetim işleviyle değişir.
revoke all on public.music_tracks from anon, authenticated;
grant select on public.music_tracks to authenticated;
alter table public.music_tracks add column if not exists source_url text;
create unique index if not exists music_tracks_url on public.music_tracks(audio_url);

create or replace function public.guard_song() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.audio_url is null or (tg_op = 'UPDATE' and new.audio_url is not distinct from old.audio_url) then return new; end if;
  if new.audio_url !~ '^(https://|asset://audio/)' or char_length(new.audio_url) > 800 then raise exception 'sarki_gecersiz' using errcode = '22023'; end if;
  if exists(select 1 from music_blocks b where b.audio_url = new.audio_url) then raise exception 'sarki_kapali' using errcode = '22023'; end if;
  return new;
end $$;
revoke all on function public.guard_song() from public, anon, authenticated;
create trigger guard_song before insert or update of audio_url on public.posts for each row execute function public.guard_song();
create trigger guard_song before insert or update of audio_url on public.stories for each row execute function public.guard_song();

-- Seçim ekranı kapatılan şarkıları göstermez.
create or replace function public.blocked_songs(p_urls text[]) returns text[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(audio_url), '{}') from music_blocks where auth.uid() is not null and audio_url = any(p_urls[1:100])
$$;

create or replace function public.staff_music() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform _need_staff(true);
  return jsonb_build_object(
    'used', (select coalesce(jsonb_agg(x order by x.uses desc, x.last desc), '[]') from (
      select u.audio_url as url, max(u.title) as title, max(u.artist) as artist, max(u.license) as license, max(u.link) as link, count(*) as uses, max(u.at) as last, exists(select 1 from music_tracks m where m.audio_url = u.audio_url and m.active) as featured
      from (select audio_url, audio_title title, coalesce(audio_artist, audio_meta->>'artist') artist, audio_meta->>'license' license, audio_meta->>'link' link, created_at at from posts where audio_url is not null
        union all select audio_url, audio_title, audio_meta->>'artist', audio_meta->>'license', audio_meta->>'link', created_at from stories where audio_url is not null) u
      group by u.audio_url order by count(*) desc, max(u.at) desc limit 60) x),
    'featured', (select coalesce(jsonb_agg(jsonb_build_object('url', m.audio_url, 'title', m.title, 'artist', m.artist, 'license', m.license_label, 'link', m.source_url) order by m.created_at desc), '[]') from music_tracks m where m.active),
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('url', b.audio_url, 'title', b.title, 'at', b.created_at) order by b.created_at desc), '[]') from music_blocks b));
end $$;

create or replace function public.staff_song_feature(p_song jsonb, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
declare v_url text := p_song->>'url';
begin
  perform _need_staff(true);
  if coalesce(v_url, '') !~ '^https://' or coalesce(trim(p_song->>'title'), '') = '' then raise exception 'sarki_gecersiz' using errcode = '22023'; end if;
  if p_on then
    insert into music_tracks(title, artist, audio_url, cover_url, duration_seconds, provider, license_label, source_url)
    values(left(p_song->>'title', 160), left(coalesce(p_song->>'artist', ''), 160), v_url, p_song->>'cover', (p_song->>'seconds')::int, left(coalesce(p_song->>'provider', ''), 60), left(coalesce(p_song->>'license', ''), 60), p_song->>'link')
    on conflict (audio_url) do update set active = true, created_at = now();
  else
    update music_tracks set active = false where audio_url = v_url;
  end if;
  perform _staff_log(case when p_on then 'sarki_one_cikti' else 'sarki_geri_cekildi' end, 'song', v_url, jsonb_build_object('ad', p_song->>'title'));
end $$;

-- Kapatılan şarkı yayındaki gönderi ve hikâyelerden de kalkar; içeriğin kendisi durur.
create or replace function public.staff_song_block(p_url text, p_title text, p_on boolean) returns int language plpgsql security definer set search_path = public as $$
declare n int := 0; k int;
begin
  perform _need_staff(true);
  if p_on then
    insert into music_blocks(audio_url, title, blocked_by) values(p_url, left(coalesce(p_title, ''), 160), auth.uid()) on conflict do nothing;
    update music_tracks set active = false where audio_url = p_url;
    update posts set audio_url = null, audio_title = null, audio_artist = null, audio_meta = null where audio_url = p_url; get diagnostics n = row_count;
    update stories set audio_url = null, audio_title = null, music_label = null, audio_meta = null, editor_overlays = coalesce((select jsonb_agg(o) from jsonb_array_elements(editor_overlays) o where o->>'kind' <> 'music'), '[]'::jsonb) where audio_url = p_url; get diagnostics k = row_count;
  else
    delete from music_blocks where audio_url = p_url; k := 0;
  end if;
  perform _staff_log(case when p_on then 'sarki_kapatildi' else 'sarki_acildi' end, 'song', p_url, jsonb_build_object('ad', p_title, 'icerik', n + k));
  return n + k;
end $$;

do $$ declare f text; begin
  foreach f in array array['blocked_songs(text[])','staff_music()','staff_song_feature(jsonb,boolean)','staff_song_block(text,text,boolean)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
