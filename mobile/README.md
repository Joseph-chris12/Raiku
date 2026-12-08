# Raiku Absen (Flutter)

Aplikasi absensi kantor untuk HP, multi-perusahaan. Setiap perusahaan punya admin
dan karyawannya sendiri; data tidak tercampur antar perusahaan.

## Alur

1. **Buka aplikasi** → layar sambutan dengan 2 kotak: **Buat baru** atau **Masuk**.
2. **Buat baru** → isi nama perusahaan, nama admin, email, kata sandi. Perusahaan
   dibuat dan email itu menjadi **admin**-nya, lalu langsung masuk.
3. **Admin** → tab *Kehadiran* (rekap per tanggal: Hadir / Telat / Alpa / Belum
   lengkap) dan tab *Karyawan* (tambah karyawan, aktif/nonaktifkan akun).
   Karyawan diberi kode otomatis per perusahaan (E001, E002, …).
   Ikon ⚙ → **Lokasi kantor**: atur titik kantor dan radius absen perusahaan
   (pakai lokasi HP sekarang, tempel link Google Maps, atau ketik koordinat).
   Selama belum diatur, karyawan belum bisa absen.
4. **Masuk** → admin maupun karyawan login dengan email; aplikasi mengarahkan ke
   `/admin` atau `/user` sesuai peran.
5. **Karyawan** → absen masuk/pulang (cek GPS di area kantor → selfie → kirim),
   riwayat hari ini.

## Tampilan

Mengikuti desain web Raiku (`raiku/web/static/app.css`): latar kertas, kartu
bergaris hitam 1px tanpa bayangan, font Space Grotesk + IBM Plex Mono (file
TTF di `assets/fonts/`, dikonversi dari font web). Bedanya, warna aksi
memakai coklat muda `#C7A07A` (teks hitam di atasnya) dan coklat tua
`#7A4A24` untuk teks/garis berwarna, bukan kobalt. Semua warna ada di
`lib/core/theme/app_theme.dart` (`Raiku.accent`, `Raiku.accentDeep`, dst).

## Model data

| Tabel | Kolom penting |
|---|---|
| `companies` | `id`, `name`, `office` (`name`, `lat`, `lng`, `radius_m`) |
| `accounts` | `email` (unik global), `company_id`, `role` (admin/user), `employee_code`, `department`, `active`, `salt`, `password_hash` |
| `events` | `company_id`, `employee_code`, `type`, `timestamp`, lokasi, jarak |

Semua query difilter dengan `company_id`. Karena email unik global, email cukup
untuk mengetahui perusahaannya saat login. Kata sandi disimpan sebagai hash
(sha256 + salt), bukan teks asli.

Di mode mock, tabel ini disimpan di HP (`shared_preferences`, lihat
`lib/data/local_db.dart`). Menghapus aplikasi = menghapus semua data.

## Menjalankan

```bash
cd mobile
flutter pub get
flutter run                     # mode mock: tanpa backend
flutter test
```

Tidak ada akun bawaan: mulai dari **Buat baru** untuk membuat perusahaan pertama.

Di simulator iOS, set lokasi simulator ke titik kantor yang diatur admin supaya
lolos geofence, mis.:

```bash
xcrun simctl location booted set -6.175392,106.827153
```

Simulator tidak punya kamera; di mode mock muncul tombol "Lewati foto".

## Versi web (Vercel)

Live: https://raiku-absen.vercel.app (mode mock: data tersimpan di browser
masing-masing, tidak dibagi antar perangkat).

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
| `USE_MOCK` | `true` | `false` = pakai server Raiku |
| `API_BASE_URL` | `http://localhost:8000` | Alamat server Raiku |
| `REJECT_FAKE_GPS` | `!USE_MOCK` | Tolak lokasi palsu / simulasi |

Titik kantor dan radius diatur per perusahaan oleh admin di aplikasi (tidak
lagi di `app_config.dart`). Link Google Maps dibaca tanpa API key: koordinat
diambil dari URL-nya. Link pendek `maps.app.goo.gl` hanya bisa dibuka di
Android/iOS; di versi web tempel link lengkap `google.com/maps/...`.

## Struktur

```
lib/
  core/        config, router (penjaga peran), theme, widgets bersama, validators
  data/        local_db.dart (penyimpanan lokal untuk mode mock)
  services/    location_service.dart (izin GPS, geofence, deteksi fake GPS),
               maps_link/ (baca koordinat dari link Google Maps)
  features/
    auth/        sambutan, daftar perusahaan, login, sesi (AuthRepository + mock)
    company/     karyawan (MemberRepository) + lokasi kantor (CompanyRepository)
    attendance/  halaman user + alur absen (AttendanceRepository: mock & Raiku)
    admin/       halaman admin
```

Data diakses lewat interface (`AuthRepository`, `MemberRepository`,
`AttendanceRepository`), jadi mengganti mock dengan backend sungguhan tidak
menyentuh halaman.

## Belum dikerjakan

- Backend sungguhan untuk akun & perusahaan (server Raiku belum punya
  autentikasi, peran, maupun konsep perusahaan).
- Endpoint absen dari HP (`POST /api/mobile/clock`): `/api/recognize` yang ada
  butuh beberapa frame berturut-turut, jadi satu selfie tidak akan tercatat.
- Filter `company_id` di server untuk rekap kehadiran.
- Lupa kata sandi / ganti kata sandi.
- Liveness / anti-spoofing untuk selfie.
