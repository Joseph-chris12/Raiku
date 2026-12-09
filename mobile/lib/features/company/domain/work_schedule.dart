import '../../attendance/domain/attendance_record.dart';

/// Zona waktu kantor. Indonesia tidak memakai jam musim panas, jadi selisih
/// UTC-nya tetap. [iana] disimpan di database (dipakai `at time zone`).
enum OfficeZone {
  wib('Asia/Jakarta', 'WIB', 7),
  wita('Asia/Makassar', 'WITA', 8),
  wit('Asia/Jayapura', 'WIT', 9);

  const OfficeZone(this.iana, this.label, this.utcOffsetHours);
  final String iana;
  final String label;
  final int utcOffsetHours;

  static OfficeZone fromIana(Object? v) =>
      values.firstWhere((z) => z.iana == v, orElse: () => wib);
}

/// Jam absen perusahaan, diatur admin. Semua jam dalam menit sejak 00.00
/// waktu kantor ([zone]), dan dibandingkan dengan **jam server**, bukan jam
/// HP. Database memeriksa ulang di `private.check_attendance_time`.
class WorkSchedule {
  const WorkSchedule({
    this.clockInFrom = 5 * 60,
    this.lateAfter = 9 * 60 + 15,
    this.clockOutFrom = 17 * 60,
    this.zone = OfficeZone.wib,
  });

  /// Absen masuk paling cepat.
  final int clockInFrom;

  /// Masuk setelah jam ini dihitung telat.
  final int lateAfter;

  /// Absen pulang paling cepat.
  final int clockOutFrom;
  final OfficeZone zone;

  /// Urutan harus masuk dibuka ≤ batas telat < pulang (shift malam belum
  /// didukung).
  bool get isValid =>
      clockInFrom >= 0 &&
      clockInFrom <= lateAfter &&
      lateAfter < clockOutFrom &&
      clockOutFrom < 24 * 60;

  /// [t] sebagai jam dinding kantor (objek UTC berisi jam lokal kantor).
  DateTime officeTime(DateTime t) =>
      t.toUtc().add(Duration(hours: zone.utcOffsetHours));

  int minuteOfDay(DateTime t) {
    final o = officeTime(t);
    return o.hour * 60 + o.minute;
  }

  /// Masuk pada [clockIn] dihitung telat?
  bool isLate(DateTime clockIn) => minuteOfDay(clockIn) > lateAfter;

  /// Pesan bila absen [type] belum boleh pada [now] (jam server), atau null.
  String? blockReason(ClockType type, DateTime now) {
    final from = type == ClockType.clockIn ? clockInFrom : clockOutFrom;
    final current = minuteOfDay(now);
    if (current >= from) return null;
    final what = type == ClockType.clockIn ? 'Absen masuk' : 'Absen pulang';
    return '$what baru bisa mulai pukul ${format(from)} ${zone.label} '
        '(sekarang ${format(current)} ${zone.label}).';
  }

  /// 555 → "09.15".
  static String format(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}.'
      '${(minutes % 60).toString().padLeft(2, '0')}';

  /// "09:15:00" (kolom `time` Postgres) → 555.
  static int? parseTime(Object? v) {
    if (v is! String) return null;
    final p = v.split(':');
    if (p.length < 2) return null;
    final h = int.tryParse(p[0]), m = int.tryParse(p[1]);
    return h == null || m == null ? null : h * 60 + m;
  }

  static String toTime(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
      '${(minutes % 60).toString().padLeft(2, '0')}';

  /// Kolom tabel `companies` (Supabase) / baris mock.
  Map<String, dynamic> toRow() => {
    'clock_in_from': toTime(clockInFrom),
    'late_after': toTime(lateAfter),
    'clock_out_from': toTime(clockOutFrom),
    'timezone': zone.iana,
  };

  factory WorkSchedule.fromRow(Map<String, dynamic>? r) {
    const d = WorkSchedule();
    if (r == null) return d;
    return WorkSchedule(
      clockInFrom: parseTime(r['clock_in_from']) ?? d.clockInFrom,
      lateAfter: parseTime(r['late_after']) ?? d.lateAfter,
      clockOutFrom: parseTime(r['clock_out_from']) ?? d.clockOutFrom,
      zone: OfficeZone.fromIana(r['timezone']),
    );
  }
}
