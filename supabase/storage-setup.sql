-- Create/repair the public content bucket and its access policies.
-- Safe to rerun. Run from the Supabase SQL Editor using the postgres role.

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('onphone-public-files','onphone-public-files',true,10485760,
  array['image/jpeg','image/png','image/webp','application/pdf','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict(id) do update set public=true,file_size_limit=10485760,
  allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "public read OnPhone publication files" on storage.objects;
create policy "public read OnPhone publication files" on storage.objects for select to anon,authenticated
  using(bucket_id='onphone-public-files');

drop policy if exists "owners upload OnPhone publication files" on storage.objects;
create policy "owners upload OnPhone publication files" on storage.objects for insert to authenticated
  with check(bucket_id='onphone-public-files' and public.has_staff_role(array['owner','admin']::public.staff_role[]));

drop policy if exists "owners update OnPhone publication files" on storage.objects;
create policy "owners update OnPhone publication files" on storage.objects for update to authenticated
  using(bucket_id='onphone-public-files' and public.has_staff_role(array['owner','admin']::public.staff_role[]))
  with check(bucket_id='onphone-public-files' and public.has_staff_role(array['owner','admin']::public.staff_role[]));

drop policy if exists "owners delete OnPhone publication files" on storage.objects;
create policy "owners delete OnPhone publication files" on storage.objects for delete to authenticated
  using(bucket_id='onphone-public-files' and public.has_staff_role(array['owner','admin']::public.staff_role[]));
