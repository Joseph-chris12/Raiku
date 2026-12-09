import 'dart:typed_data';

import '../domain/attendance_record.dart';

class AttendanceException implements Exception {
  const AttendanceException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Kontrak data absensi. Semua query dibatasi ke satu perusahaan.
/// [MockAttendanceRepository] menyimpan di HP; [SupabaseAttendanceRepository]
/// menyimpan di Supabase.
abstract interface class AttendanceRepository {
  /// Kirim absen (lokasi + foto selfie bila ada). [faceScore]: kemiripan
  /// selfie dengan foto wajah terdaftar (0..1), null bila tidak dicek.
  Future<ClockEvent> submit(
    ClockEvent event, {
    Uint8List? photo,
    double? faceScore,
  });

  /// Foto wajah terdaftar milik pengguna yang sedang login, atau null bila
  /// admin belum mendaftarkannya.
  Future<Uint8List?> myFacePhoto();

  /// Riwayat absen satu karyawan pada [day].
  Future<List<ClockEvent>> eventsFor(
    String companyId,
    String employeeCode,
    DateTime day,
  );

  /// Rekap semua karyawan aktif perusahaan pada [day] (khusus admin).
  Future<List<AttendanceRow>> dailyReport(String companyId, DateTime day);
}
