# Raiku Absen (Flutter)

Aplikasi absensi kantor untuk HP, multi-perusahaan. Setiap perusahaan punya admin
dan karyawannya sendiri; data tidak tercampur antar perusahaan.

## Alur

1. **Buka aplikasi** → layar sambutan dengan 2 kotak: **Buat baru** atau **Masuk**.
2. **Buat baru** → isi nama perusahaan, nama admin, email, kata sandi. Perusahaan
   dibuat dan email itu menjadi **admin**-nya, lalu langsung masuk.
3. **Admin** → tab *Kehadiran* (rekap per tanggal: Hadir / Telat / Alpa / Belum
   lengkap) dan tab *Karyawan* (tambah karyawan, aktif/nonaktifkan akun).
   Saat menambah karyawan, **foto wajah wajib diambil/diunggah dulu** (harus
   satu wajah yang jelas); foto ini dicocokkan dengan selfie saat absen supaya
   tidak bisa titip absen. Admin bisa mengganti foto wajah dari daftar karyawan.
   Karyawan diberi kode otomatis per perusahaan (E001, E002, …).
   Ikon ⚙ → **Lokasi kantor**: atur titik kantor dan radius absen perusahaan
   (pakai lokasi HP sekarang, tempel link Google Maps, atau ketik koordinat).
   Selama belum diatur, karyawan belum bisa absen.
4. **Masuk** → admin maupun karyawan login dengan email; aplikasi mengarahkan ke
   `/admin` atau `/user` sesuai peran.
5. **Karyawan** → absen masuk/pulang (cek GPS di area kantor → selfie →
   cocokkan wajah dengan foto terdaftar → kirim), riwayat hari ini. Kalau
   wajah tidak cocok, absen ditolak.

## Verifikasi wajah (anti titip absen)

Berjalan **di HP/browser**, tanpa server tambahan, memakai model InsightFace
`buffalo_s` lewat ONNX Runtime (`flutter_onnxruntime`; di web onnxruntime-web
dari CDN jsDelivr, lihat `web/index.html`):

1. `det_500m.onnx` (SCRFD, 2,5 MB): cari wajah dan 5 titik (mata, hidung, mulut).
2. Wajah diluruskan ke 112×112, lalu `w600k_mbf.onnx` (MobileFaceNet ArcFace,
   13,6 MB) menghasilkan vektor 512 angka.
3. Kemiripan kosinus selfie vs foto terdaftar ≥ `FACE_MATCH_THRESHOLD`
   (default 0,40) = cocok. Pada uji coba: orang yang sama 0,95, orang berbeda 0,22.

Kode di `lib/services/face/` (`face_math.dart` diuji terhadap hasil InsightFace
Python di `test/face_math_test.dart`). Foto wajah disimpan di bucket privat
`faces` (`<company_id>/<user_id>.jpg`): karyawan hanya bisa membaca fotonya
sendiri dan tidak bisa menggantinya; hanya admin yang bisa mengunggah/mengganti.
Skor kemiripan tiap absen disimpan di `attendance_events.face_score`.

**Lisensi model:** model InsightFace hanya untuk penggunaan **non-komersial /
riset**. Untuk dipakai komersial perlu lisensi dari InsightFace atau ganti
dengan model berlisensi bebas.

Batasan: belum ada *liveness* (foto/layar berisi wajah karyawan masih bisa
lolos), dan pencocokan dilakukan di perangkat, jadi skor dilaporkan klien.

## Tampilan

Mengikuti desain web Raiku (`raiku/web/static/app.css`): latar kertas, kartu
bergaris hitam 1px tanpa bayangan, font Space Grotesk + IBM Plex Mono (file
TTF di `assets/fonts/`, dikonversi dari font web). Bedanya, warna aksi
memakai coklat muda `#C7A07A` (teks hitam di atasnya) dan coklat tua
`#7A4A24` untuk teks/garis berwarna, bukan kobalt. Semua warna ada di
`lib/core/theme/app_theme.dart` (`Raiku.accent`, `Raiku.accentDeep`, dst).

## Backend: Supabase

Data disimpan di proyek Supabase **`raiku-absen`** (region Singapore). Skema
ada di `supabase/migrations/`, Edge Function di `supabase/functions/`.

| Tabel | Kolom penting |
|---|---|
| `companies` | `id`, `name`, `office_name`, `office_lat`, `office_lng`, `office_radius_m` |
| `profiles` | `user_id` (= akun Supabase Auth), `company_id`, `email`, `role` (admin/user), `employee_code`, `department`, `active`, `face_path` |
| `attendance_events` | `company_id`, `user_id`, `employee_code`, `type`, `ts`, lokasi, jarak, `photo_path`, `face_score` |

- **Login** pakai Supabase Auth (email + kata sandi).
- **RLS** di semua tabel: anggota hanya melihat perusahaannya sendiri; karyawan
  hanya melihat profil dan absennya sendiri; hanya admin yang bisa mengubah
  lokasi kantor dan mengaktifkan/menonaktifkan karyawan.
- **Waktu absen, kode karyawan, dan perusahaan diisi database** (trigger), jadi
  tidak bisa dipalsukan dari HP. Akun nonaktif ditolak saat absen.
- **Selfie** di bucket Storage privat `selfies`, path
  `<company_id>/<user_id>/<waktu>.jpg`.
- **Edge Function** (butuh kunci server, jadi tidak di aplikasi):
  - `register-company`: buat perusahaan + akun admin (tanpa email konfirmasi).
  - `create-member`: admin menambah karyawan; perusahaan diambil dari profil
    admin, kode karyawan (E001, …) dibuat otomatis. Foto wajah (JPEG) wajib
    dan disimpan ke bucket `faces`; kalau gagal, akun dibatalkan.

Kunci yang ada di aplikasi (`lib/core/config/app_config.dart`) adalah kunci
*publishable*: memang untuk klien dan aman disebar; keamanan data dijaga RLS.

Mode mock (`--dart-define=USE_MOCK=true`) masih ada untuk uji coba tanpa
internet: data disimpan di HP (`lib/data/local_db.dart`).

## Menjalankan

```bash
cd mobile
flutter pub get
flutter run                     # pakai Supabase
flutter run --dart-define=USE_MOCK=true   # tanpa backend, data di HP
flutter test
```

Tidak ada akun bawaan: mulai dari **Buat baru** untuk membuat perusahaan pertama.

Di simulator iOS, set lokasi simulator ke titik kantor yang diatur admin supaya
lolos geofence, mis.:

```bash
xcrun simctl location booted set -6.175392,106.827153
```

Simulator tidak punya kamera; di build debug (dan mode mock) muncul tombol
"Pilih selfie dari galeri (debug)" yang tetap melewati pencocokan wajah.
Minimal iOS 16 (syarat ONNX Runtime).

## Versi web (Vercel)

Live: https://raiku-absen.vercel.app (pakai Supabase yang sama dengan
aplikasi HP, jadi akun dan data absen tersinkron antar perangkat).

Deploy ulang setelah ada perubahan:

```bash
cd mobile
flutter build web --release
npx vercel deploy build/web --prod
```

Saat pertama kali, Vercel menanyakan proyek; pilih `raiku-absen` yang sudah ada.
Kamera dan GPS di browser hanya jalan lewat HTTPS (Vercel sudah HTTPS).

## Konfigurasi (`--dart-define`)

| Kunci | Default | Arti |
|---|---|---|
| `USE_MOCK` | `false` | `true` = tanpa backend, data di HP |
| `SUPABASE_URL` | proyek `raiku-absen` | Alamat proyek Supabase |
| `SUPABASE_KEY` | kunci publishable `raiku-absen` | Kunci klien Supabase |
| `REJECT_FAKE_GPS` | `true` di build release | Tolak lokasi palsu / simulasi |
| `FACE_MATCH_THRESHOLD` | `0.40` | Batas kemiripan wajah (0..1) agar absen diterima |

Titik kantor dan radius diatur per perusahaan oleh admin di aplikasi (tidak
lagi di `app_config.dart`). Link Google Maps dibaca tanpa API key: koordinat
diambil dari URL-nya. Link pendek `maps.app.goo.gl` hanya bisa dibuka di
Android/iOS; di versi web tempel link lengkap `google.com/maps/...`.

## Struktur

```
lib/
  core/        config, router (penjaga peran), theme, widgets bersama, validators
  data/        supabase/ (konversi baris), local_db.dart (mode mock)
  services/    location_service.dart (izin GPS, geofence, deteksi fake GPS),
               maps_link/ (baca koordinat dari link Google Maps),
               face/ (deteksi + pencocokan wajah di perangkat)
  features/
    auth/        sambutan, daftar perusahaan, login, sesi (AuthRepository)
    company/     karyawan (MemberRepository) + lokasi kantor (CompanyRepository)
    attendance/  halaman user + alur absen (AttendanceRepository)
    admin/       halaman admin
```

Data diakses lewat interface (`AuthRepository`, `MemberRepository`,
`CompanyRepository`, `AttendanceRepository`), masing-masing dengan versi
Supabase dan mock, jadi halaman tidak tahu data disimpan di mana.

## Belum dikerjakan

- Geofence dicek di HP; server belum menolak absen di luar radius.
- Admin melihat foto selfie karyawan di rekap.
- Lupa kata sandi / ganti kata sandi.
- Liveness / anti-spoofing untuk selfie (foto dari foto masih bisa lolos).
- Pencocokan wajah di server (sekarang di HP; skor dikirim aplikasi).
