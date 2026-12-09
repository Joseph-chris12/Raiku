-- Foto wajah terdaftar per karyawan, untuk mencocokkan selfie saat absen
-- (supaya tidak bisa titip absen). Foto diunggah saat admin menambah
-- karyawan (Edge Function create-member) dan bisa diganti admin.
-- Path: <company_id>/<user_id>.jpg

alter table public.profiles add column face_path text;

-- Kemiripan selfie dengan foto terdaftar (0..1) yang dihitung aplikasi.
-- null = tidak dicek.
alter table public.attendance_events add column face_score double precision;

grant update (active, face_path) on public.profiles to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('faces', 'faces', false, 2097152, array['image/jpeg']);

create policy "lihat foto wajah sendiri, admin semua" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'faces'
    and (storage.foldername(name))[1] = (select private.my_company())::text
    and (
      name = (select private.my_company())::text || '/' || (select auth.uid())::text || '.jpg'
      or (select private.is_admin())
    )
  );

create policy "admin mengunggah foto wajah" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'faces'
    and (storage.foldername(name))[1] = (select private.my_company())::text
    and (select private.is_admin())
  );

create policy "admin mengganti foto wajah" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'faces'
    and (storage.foldername(name))[1] = (select private.my_company())::text
    and (select private.is_admin())
  )
  with check (
    bucket_id = 'faces'
    and (storage.foldername(name))[1] = (select private.my_company())::text
    and (select private.is_admin())
  );
