-- Dosya depoları: herkes yalnız kendi klasörüne yazar
create policy medya_yukle on storage.objects for insert to authenticated with check (bucket_id in ('post-media','profile-media','message-media') and (storage.foldername(name))[1] = auth.uid()::text);
create policy medya_guncelle on storage.objects for update to authenticated using (bucket_id in ('post-media','profile-media','message-media') and (storage.foldername(name))[1] = auth.uid()::text) with check (bucket_id in ('post-media','profile-media','message-media') and (storage.foldername(name))[1] = auth.uid()::text);
create policy medya_sil on storage.objects for delete to authenticated using (bucket_id in ('post-media','profile-media','message-media') and (storage.foldername(name))[1] = auth.uid()::text);
create policy medya_kendi on storage.objects for select to authenticated using (bucket_id in ('post-media','profile-media','message-media') and (storage.foldername(name))[1] = auth.uid()::text);
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('profile-media','profile-media','t','10485760','{image/jpeg,image/png,image/webp}') on conflict(id) do nothing;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('message-media','message-media','t',null,null) on conflict(id) do nothing;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('post-media','post-media','t','104857600','{image/jpeg,image/png,image/webp,image/gif,video/mp4,video/quicktime,video/webm,video/x-m4v,audio/mpeg,audio/wav,audio/ogg,audio/mp4}') on conflict(id) do nothing;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('app-releases','app-releases','t',null,null) on conflict(id) do nothing;
