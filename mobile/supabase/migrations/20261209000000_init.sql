-- Raiku Absen: perusahaan, akun, dan absensi. Semua data dibatasi per
-- perusahaan lewat RLS; akun dibuat lewat Edge Function (register-company,
-- create-member) karena membuat akun untuk orang lain butuh kunci server.

create table public.companies (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) > 0),
  -- Lokasi kantor untuk absen; null = admin belum mengaturnya.
  office_name text,
  office_lat double precision check (office_lat between -90 and 90),
  office_lng double precision check (office_lng between -180 and 180),
  office_radius_m double precision check (office_radius_m between 30 and 1000),
  created_at timestamptz not null default now()
);

create table public.profiles (
  user_id uuid primary key references auth.users on delete cascade,
  company_id uuid not null references public.companies on delete cascade,
  email text not null unique,
  name text not null,
  role text not null check (role in ('admin', 'user')),
  -- Kode karyawan per perusahaan (E001, ...); admin tidak punya.
  employee_code text,
  department text not null default '',
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, employee_code)
);
create index profiles_company_idx on public.profiles (company_id);

create table public.attendance_events (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies on delete cascade,
  user_id uuid not null references public.profiles (user_id) on delete cascade,
  employee_code text not null,
  type text not null check (type in ('clockIn', 'clockOut')),
  ts timestamptz not null default now(),
  latitude double precision not null,
  longitude double precision not null,
  distance_m double precision not null,
  photo_path text
);
create index attendance_company_ts_idx on public.attendance_events (company_id, ts);
create index attendance_user_ts_idx on public.attendance_events (user_id, ts);

-- Helper untuk policy. Di skema private supaya tidak terekspos lewat API.
create schema if not exists private;
grant usage on schema private to authenticated;

create function private.my_company() returns uuid
language sql stable security definer set search_path = '' as $$
  select company_id from public.profiles
  where user_id = (select auth.uid()) and active
$$;

create function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles
    where user_id = (select auth.uid()) and role = 'admin' and active
  )
$$;

grant execute on function private.my_company() to authenticated;
grant execute on function private.is_admin() to authenticated;

-- Waktu, perusahaan, dan kode karyawan diisi server, bukan dari HP.
create function private.fill_attendance_event() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  p public.profiles;
begin
  select * into p from public.profiles where user_id = new.user_id;
  if p is null or not p.active or p.employee_code is null then
    raise exception 'Akun ini tidak bisa absen.';
  end if;
  new.ts := now();
  new.company_id := p.company_id;
  new.employee_code := p.employee_code;
  return new;
end
$$;

create trigger attendance_events_fill
before insert on public.attendance_events
for each row execute function private.fill_attendance_event();

-- RLS ---------------------------------------------------------------------

alter table public.companies enable row level security;
alter table public.profiles enable row level security;
alter table public.attendance_events enable row level security;

create policy "anggota melihat perusahaannya" on public.companies
  for select to authenticated
  using (id = (select private.my_company()));

create policy "admin mengubah perusahaannya" on public.companies
  for update to authenticated
  using (id = (select private.my_company()) and (select private.is_admin()))
  with check (id = (select private.my_company()));

create policy "lihat akun sendiri dan rekan sekantor" on public.profiles
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or company_id = (select private.my_company())
  );

create policy "admin mengaktifkan karyawan" on public.profiles
  for update to authenticated
  using (
    company_id = (select private.my_company())
    and role = 'user'
    and (select private.is_admin())
  )
  with check (company_id = (select private.my_company()));

-- Admin hanya boleh mengubah kolom active (dan perusahaan: nama + kantor).
revoke update on public.profiles from authenticated, anon;
grant update (active) on public.profiles to authenticated;
revoke update on public.companies from authenticated, anon;
grant update (name, office_name, office_lat, office_lng, office_radius_m)
  on public.companies to authenticated;
revoke insert, delete on public.companies, public.profiles from authenticated, anon;

create policy "lihat absen sendiri, admin semua" on public.attendance_events
  for select to authenticated
  using (
    company_id = (select private.my_company())
    and (user_id = (select auth.uid()) or (select private.is_admin()))
  );

create policy "karyawan absen untuk dirinya" on public.attendance_events
  for insert to authenticated
  with check (user_id = (select auth.uid()));

revoke update, delete on public.attendance_events from authenticated, anon;

-- Foto selfie -------------------------------------------------------------
-- Path: <company_id>/<user_id>/<waktu>.jpg

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('selfies', 'selfies', false, 5242880, array['image/jpeg', 'image/png']);

create policy "karyawan unggah selfie sendiri" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'selfies'
    and (storage.foldername(name))[1] = (select private.my_company())::text
    and (storage.foldername(name))[2] = (select auth.uid())::text
  );

create policy "lihat selfie sendiri, admin semua" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'selfies'
    and (storage.foldername(name))[1] = (select private.my_company())::text
    and (
      (storage.foldername(name))[2] = (select auth.uid())::text
      or (select private.is_admin())
    )
  );
