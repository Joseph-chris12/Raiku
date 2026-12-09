# Raiku (Flutter)

Aplikasi absensi kantor untuk HP, multi-perusahaan. Setiap perusahaan punya admin
dan karyawannya sendiri; data tidak tercampur antar perusahaan.

## Alur

1. **Buka aplikasi** → layar sambutan dengan 2 kotak: **Buat baru** atau **Masuk**.
2. **Buat baru** → isi nama perusahaan, nama admin, email, kata sandi. Perusahaan
   dibuat dan email itu menjadi **admin**-nya, lalu langsung masuk.
3. **Admin** → tab *Kehadiran* (rekap per tanggal: Hadir / Telat / Alpa / Belum
   lengkap) dan tab *Karyawan* (tambah karyawan, aktif/nonaktifkan akun).
   Saat menambah karyawan, **foto wajah wajib diambil/diunggah dulu** (harus
   satu wajah yang jelas). Fotonya tidak disimpan: aplikasi hanya menyimpan
   pola wajahnya untuk mencocokkan selfie saat absen, supaya tidak bisa titip
   absen. Admin bisa mendaftarkan ulang wajah dari daftar karyawan.
   Karyawan diberi kode otomatis per perusahaan (E001, E002, …).
   Ikon ⚙ → **Lokasi kantor**: atur titik kantor dan radius absen perusahaan
   (pakai lokasi HP sekarang, tempel link Google Maps, atau ketik koordinat).
   Selama belum diatur, karyawan belum bisa absen.
   Ikon ⚙ → **Jam kerja**: atur zona waktu kantor (WIB/WITA/WIT), jam absen
   masuk dibuka, batas telat, dan jam absen pulang paling cepat.
4. **Masuk** → admin maupun karyawan login dengan email; aplikasi mengarahkan ke
   `/admin` atau `/user` sesuai peran.
5. **Karyawan** → absen masuk/pulang (cek GPS di area kantor → selfie →
   cocokkan wajah → kirim), riwayat hari ini. Absen ditolak kalau wajah tidak
   cocok, kalau selfie-nya sama dengan absen sebelumnya, atau kalau belum
   jamnya (lihat *Jam kerja dan jam server*). Halaman utama menampilkan jam
   server dan jadwal absen perusahaan. Setelah absen tersimpan muncul **slip
   absensi** (jam server, nama, jarak ke kantor, kemiripan wajah dari server,
   kode slip) yang tertutup sendiri setelah 8 detik. Barcode di slip hanya
   hiasan, tidak untuk dipindai.

## Jam kerja dan jam server

Jam HP bisa salah atau sengaja diubah, jadi semua aturan jam memakai **jam
server** (Postgres `now()`):

- Aplikasi memanggil RPC `server_time()`, menghitung selisihnya dengan jam HP
  (dikoreksi setengah waktu perjalanan request), lalu menampilkan jam server
  yang berjalan tiap detik dalam zona waktu kantor.
- Admin mengatur per perusahaan (default di kurung):
  - **Absen masuk dibuka** (05.00): sebelum jam ini absen masuk ditolak.
  - **Batas jam masuk** (09.15): masuk setelah jam ini dihitung *Telat*.
  - **Absen pulang paling cepat** (17.00): sebelum jam ini absen pulang ditolak.
  - **Zona waktu kantor** (WIB). Jam di atas dibaca dalam zona ini.
- Aplikasi menolak lebih dulu dengan pesan yang jelas, dan database memeriksa
  ulang di trigger `check_attendance_time`, jadi aturan tidak bisa dilewati
  dengan memodifikasi aplikasi.
- Urutan harus *dibuka ≤ batas telat < pulang*. Shift malam (melewati tengah
  malam) belum didukung.

## Verifikasi wajah (anti titip absen)

Berjalan **di HP/browser**, tanpa server tambahan, memakai model InsightFace
`buffalo_s` lewat ONNX Runtime (`flutter_onnxruntime`; di web onnxruntime-web
dari CDN jsDelivr, lihat `web/index.html`):

1. `det_500m.onnx` (SCRFD, 2,5 MB): cari wajah dan 5 titik (mata, hidung, mulut).
2. Wajah diluruskan ke 112×112, lalu `w600k_mbf.onnx` (MobileFaceNet ArcFace,
   13,6 MB) menghasilkan vektor 512 angka.
3. Kemiripan kosinus dibandingkan dengan pola wajah terdaftar. Pada uji coba:
   orang yang sama 0,95, orang berbeda 0,22.

**Data yang disimpan (data biometrik, disimpan seminimal mungkin):**

| Data | Disimpan | Berapa lama |
|---|---|---|
| Foto wajah pendaftaran | **Tidak**; hanya pola wajah (512 angka) di `profiles.face_embedding` | Sampai admin mendaftarkan ulang / akun dihapus |
| Foto selfie absen | Bucket privat `selfies` | **30 hari**, lalu dihapus otomatis |
| Pola wajah selfie absen | `attendance_events.face_embedding` | **30 hari**, lalu dikosongkan otomatis |
| Skor kemiripan | `attendance_events.face_score` | Tetap (hanya angka) |

Penghapusan dijalankan setiap malam pukul 02.00 WIB oleh `pg_cron` → Edge
Function `purge-face-data`.

**Aturan saat absen** (`lib/services/face/face_policy.dart`, diperiksa ulang
oleh database di `private.verify_attendance_face`, jadi skor dihitung server,
bukan dikirim aplikasi):

- **Cocok** bila kemiripan ≥ 0,40 dengan pola wajah pendaftaran *atau* dengan
  absen 30 hari terakhir yang diterima dengan skor ≥ 0,50. Jadi wajah
  **dipelajari ulang dari absen terbaru** dan tetap dikenali walau penampilan
  berubah pelan-pelan. Absen sebelum wajah didaftarkan ulang tidak dipakai.
- **Foto yang sama ditolak**: selfie dengan kemiripan ≥ 0,93 terhadap selfie
  absen mana pun dalam 30 hari terakhir dianggap foto yang dipakai ulang
  (foto yang sama setelah dikompres, diperkecil, dicerahkan, dibalik, atau
  difoto ulang tetap 0,94–0,996). Selfie baru yang asli biasanya jauh di
  bawah itu.

Kode di `lib/services/face/` (`face_math.dart` diuji terhadap hasil InsightFace
Python di `test/face_math_test.dart`, aturannya di `test/face_policy_test.dart`).

**Lisensi model:** model InsightFace hanya untuk penggunaan **non-komersial /
riset**. Untuk dipakai komersial perlu lisensi dari InsightFace atau ganti
dengan model berlisensi bebas.

Batasan: belum ada *liveness* (foto/layar berisi wajah karyawan masih bisa
lolos, kecuali foto yang sama persis dengan absen sebelumnya), dan pola wajah
dihitung di HP, jadi aplikasi yang dimodifikasi masih bisa mengirim pola
palsu.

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
| `companies` | `id`, `name`, `office_name`, `office_lat`, `office_lng`, `office_radius_m`, `clock_in_from`, `late_after`, `clock_out_from`, `timezone` |
| `profiles` | `user_id` (= akun Supabase Auth), `company_id`, `email`, `role` (admin/user), `employee_code`, `department`, `active`, `face_embedding`, `face_updated_at` |
| `attendance_events` | `company_id`, `user_id`, `employee_code`, `type`, `ts`, lokasi, jarak, `photo_path`, `face_embedding`, `face_score` |

- **Login** pakai Supabase Auth (email + kata sandi).
- **RLS** di semua tabel: anggota hanya melihat perusahaannya sendiri; karyawan
  hanya melihat profil dan absennya sendiri; hanya admin yang bisa mengubah
  lokasi kantor, jam kerja, dan mengaktifkan/menonaktifkan karyawan.
- **Waktu absen, kode karyawan, dan perusahaan diisi database** (trigger), jadi
  tidak bisa dipalsukan dari HP. Akun nonaktif ditolak saat absen, begitu juga
  absen sebelum jamnya (`check_attendance_time`, memakai jam server).
- **RPC `server_time()`**: jam database untuk ditampilkan aplikasi (hanya
  untuk pengguna yang login).
- **Selfie** di bucket Storage privat `selfies`, path
  `<company_id>/<user_id>/<waktu>.jpg`, dihapus otomatis setelah 30 hari.
- **Edge Function** (butuh kunci server, jadi tidak di aplikasi):
  - `register-company`: buat perusahaan + akun admin (tanpa email konfirmasi).
  - `create-member`: admin menambah karyawan; perusahaan diambil dari profil
    admin, kode karyawan (E001, …) dibuat otomatis. Pola wajah wajib.
  - `purge-face-data`: hapus selfie dan pola wajah absen yang lewat 30 hari.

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

### APK Android

Butuh Android SDK (`~/Library/Android/sdk`, bisa lewat Android Studio) dan
JDK bawaan Android Studio.

```bash
flutter build apk --release --split-per-abi
# build/app/outputs/flutter-apk/app-arm64-v8a-release.apk  ← untuk HP umumnya
```

Tanpa `--split-per-abi` hasilnya satu APK untuk semua prosesor (~160 MB).
Saat ini APK release ditandatangani dengan kunci debug: cukup untuk dipasang
langsung di HP, tetapi untuk Play Store perlu keystore sendiri.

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
- Menghitung pola wajah di server (sekarang di HP; server hanya memutuskan).
- Shift malam dan jadwal berbeda per hari / per karyawan; hari libur.
