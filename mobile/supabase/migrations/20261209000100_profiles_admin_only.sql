-- Karyawan cukup melihat profilnya sendiri; daftar rekan (dan email mereka)
-- hanya untuk admin.
drop policy "lihat akun sendiri dan rekan sekantor" on public.profiles;
create policy "lihat akun sendiri, admin semua" on public.profiles
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or (company_id = (select private.my_company()) and (select private.is_admin()))
  );
