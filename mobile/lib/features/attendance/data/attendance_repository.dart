import 'dart:typed_data';

import '../../../services/face/face_policy.dart';
import '../../company/domain/work_schedule.dart';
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
  /// Kirim absen (lokasi + foto selfie bila ada). [faceEmbedding]: pola
  /// wajah dari selfie. Server memeriksa ulang: ditolak bila wajah tidak
  /// cocok atau sama dengan absen sebelumnya (lihat [FacePolicy]).
  Future<ClockEvent> submit(
    ClockEvent event, {
    Uint8List? photo,
    List<double>? faceEmbedding,
  });

  /// Data pembanding wajah milik pengguna yang sedang login (pendaftaran +
  /// absen terbaru), atau null bila admin belum mendaftarkan wajahnya.
  Future<FaceReference?> myFaceReference();

  /// Riwayat absen satu karyawan pada [day].
  Future<List<ClockEvent>> eventsFor(
    String companyId,
    String employeeCode,
    DateTime day,
  );

  /// Rekap semua karyawan aktif perusahaan pada [day] (khusus admin).
  /// Telat atau tidak mengikuti [schedule] perusahaan.
  Future<List<AttendanceRow>> dailyReport(
    String companyId,
    DateTime day, {
    WorkSchedule schedule = const WorkSchedule(),
  });
}
