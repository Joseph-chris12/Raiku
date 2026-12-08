import '../domain/attendance_record.dart';

class AttendanceException implements Exception {
  const AttendanceException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Kontrak data absensi. Semua query dibatasi ke satu perusahaan.
/// [MockAttendanceRepository] dipakai sekarang; [RaikuAttendanceRepository]
/// akan memanggil server Raiku.
abstract interface class AttendanceRepository {
  /// Kirim absen (foto + lokasi). Server memverifikasi wajah.
  Future<ClockEvent> submit(ClockEvent event);

  /// Riwayat absen satu karyawan pada [day].
  Future<List<ClockEvent>> eventsFor(
    String companyId,
    String employeeCode,
    DateTime day,
  );

  /// Rekap semua karyawan aktif perusahaan pada [day] (khusus admin).
  Future<List<AttendanceRow>> dailyReport(String companyId, DateTime day);
}
