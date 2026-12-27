-- Kayıt ekranı: yalnızca "bu ad boş mu" cevabı döner, profil bilgisi vermez.
create function public.username_available(p_username text) returns boolean
language sql stable security definer set search_path = public as $$
  select not exists(select 1 from profiles where lower(username) = lower(trim(leading '@' from trim(p_username)))
    and id is distinct from auth.uid())
$$;
revoke all on function public.username_available(text) from public;
grant execute on function public.username_available(text) to anon, authenticated, service_role;

-- Kullanıcı adıyla giriş denemeleri (yalnız 'giris' sunucu fonksiyonu yazar)
create table public.login_attempts (
  id bigint generated always as identity primary key,
  username text not null,
  ip text not null,
  at timestamptz not null default now()
);
create index login_attempts_username_at on public.login_attempts(username, at);
create index login_attempts_ip_at on public.login_attempts(ip, at);
alter table public.login_attempts enable row level security;
revoke all on public.login_attempts from anon, authenticated;
grant select, insert, delete on public.login_attempts to service_role;

-- Mesajlardaki dosyalar: yalnız mesajın iki tarafı açabilir.
update storage.buckets set public = false where id = 'message-media';
create policy mesaj_dosyasi_taraflar on storage.objects for select to authenticated using (
  bucket_id = 'message-media' and exists (
    select 1 from public.direct_messages d
    where (d.sender_id = auth.uid() or d.receiver_id = auth.uid())
      and d.sender_id::text = (storage.foldername(objects.name))[1]
      and right(d.media_url, length(objects.name) + 15) = '/message-media/' || objects.name));
