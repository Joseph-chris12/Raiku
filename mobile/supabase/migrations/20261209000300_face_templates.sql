-- Foto wajah tidak disimpan lagi. Foto wajah adalah data biometrik (data
-- pribadi spesifik, UU No. 27/2022 tentang Pelindungan Data Pribadi), jadi
-- disimpan seminimal dan sesingkat mungkin:
--
-- * Pendaftaran: aplikasi admin mengubah foto jadi embedding (512 angka) di
--   HP, lalu fotonya dibuang. Hanya embedding yang disimpan di profiles.
-- * Absen: embedding selfie disimpan di attendance_events dan dipakai untuk
--   "belajar ulang" wajah dari absen terbaru, serta menolak foto yang sama
--   dipakai lagi. Embedding dan foto selfie dihapus otomatis setelah 30 hari
--   (Edge Function purge-face-data, dijalankan pg_cron setiap malam).
--
-- Angka ambang di sini sama dengan lib/services/face/face_policy.dart.

create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

-- Foto wajah lama: path dihapus, filenya dihapus purge-face-data. --------

drop policy "lihat foto wajah sendiri, admin semua" on storage.objects;
drop policy "admin mengunggah foto wajah" on storage.objects;
drop policy "admin mengganti foto wajah" on storage.objects;
alter table public.profiles drop column face_path;

-- Embedding ----------------------------------------------------------------

alter table public.profiles
  add column face_embedding real[]
    check (face_embedding is null or array_length(face_embedding, 1) = 512),
  -- Kapan wajah terakhir didaftarkan; absen sebelumnya tidak dipakai belajar.
  add column face_updated_at timestamptz;

alter table public.attendance_events
  add column face_embedding real[]
    check (face_embedding is null or array_length(face_embedding, 1) = 512);

comment on column public.attendance_events.face_score is
  'Kemiripan selfie dengan wajah terdaftar/absen terbaru, dihitung database.';

-- Admin boleh mendaftarkan wajah karyawan (RLS: hanya karyawan perusahaannya).
grant update (active, face_embedding) on public.profiles to authenticated;

create function private.cosine(a real[], b real[]) returns double precision
language sql immutable parallel safe set search_path = '' as $$
  select sum(x::float8 * y) / nullif(sqrt(sum(x::float8 * x)) * sqrt(sum(y::float8 * y)), 0)
  from unnest(a, b) as t(x, y)
$$;

create function private.touch_face() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' or new.face_embedding is distinct from old.face_embedding then
    new.face_updated_at := case when new.face_embedding is null then null else now() end;
  end if;
  return new;
end
$$;

create trigger profiles_face_touch
before insert or update of face_embedding on public.profiles
for each row execute function private.touch_face();

-- Pemeriksaan wajah setiap absen. Embedding dihitung di HP, tapi keputusan
-- dan skornya dari sini, jadi aplikasi yang diubah tidak bisa melewatinya
-- begitu saja (tetap tidak ada liveness; lihat README).
create function private.verify_attendance_face() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  p public.profiles;
  dup double precision;
  learned double precision;
  score double precision;
begin
  select * into p from public.profiles where user_id = new.user_id;
  if p.face_embedding is null then
    raise exception 'Foto wajah kamu belum didaftarkan. Minta admin menambahkan foto wajah kamu di menu Karyawan.';
  end if;
  if new.face_embedding is null then
    raise exception 'Absen harus disertai pencocokan wajah.';
  end if;

  -- Foto yang sama (atau hasil edit/foto ulangnya) dengan absen sebelumnya.
  select max(private.cosine(e.face_embedding, new.face_embedding)) into dup
  from public.attendance_events e
  where e.user_id = new.user_id
    and e.face_embedding is not null
    and e.ts > now() - interval '30 days';
  if dup >= 0.93 then
    raise exception using message = format(
      'Foto ini sama dengan absen sebelumnya (kemiripan %s%%). Ambil selfie baru langsung dari kamera.',
      round(least(dup, 1) * 100));
  end if;

  -- Belajar ulang: absen terbaru yang diterima dengan skor tinggi, sejak
  -- wajah terakhir didaftarkan.
  select max(private.cosine(e.face_embedding, new.face_embedding)) into learned
  from public.attendance_events e
  where e.user_id = new.user_id
    and e.face_embedding is not null
    and e.ts > now() - interval '30 days'
    and e.ts >= p.face_updated_at
    and e.face_score >= 0.50;

  score := greatest(private.cosine(p.face_embedding, new.face_embedding), learned);
  if score is null or score < 0.40 then
    raise exception using message = format(
      'Wajah tidak cocok dengan foto terdaftar (kemiripan %s%%). Absen harus dilakukan oleh karyawan yang bersangkutan.',
      round(greatest(coalesce(score, 0), 0) * 100));
  end if;
  new.face_score := score;
  return new;
end
$$;

-- Berjalan setelah attendance_events_fill (urutan nama).
create trigger attendance_events_verify_face
before insert on public.attendance_events
for each row execute function private.verify_attendance_face();

-- Penghapusan otomatis ------------------------------------------------------

-- Dipanggil Edge Function purge-face-data (kunci server). Mengosongkan data
-- wajah absen > 30 hari dan mengembalikan file yang harus dihapus dari
-- Storage (file tidak bisa dihapus lewat SQL).
create function public.purge_expired_face_data()
returns table (object_bucket text, object_name text)
language plpgsql security definer set search_path = '' as $$
begin
  update public.attendance_events set face_embedding = null
  where face_embedding is not null and ts < now() - interval '30 days';
  update public.attendance_events set photo_path = null
  where photo_path is not null and ts < now() - interval '30 days';
  return query
    select o.bucket_id::text, o.name::text
    from storage.objects o
    where (o.bucket_id = 'selfies' and o.created_at < now() - interval '30 days')
       or o.bucket_id = 'faces'
    limit 1000;
end
$$;
revoke execute on function public.purge_expired_face_data() from public, anon, authenticated;
grant execute on function public.purge_expired_face_data() to service_role;

-- Setiap hari pukul 02.00 WIB.
select cron.schedule(
  'purge-face-data',
  '0 19 * * *',
  $$
  select net.http_post(
    url := 'https://efydaetaeyaeabvpboqu.supabase.co/functions/v1/purge-face-data',
    headers := '{"Content-Type": "application/json"}'::jsonb,
    body := '{}'::jsonb
  )
  $$
);
