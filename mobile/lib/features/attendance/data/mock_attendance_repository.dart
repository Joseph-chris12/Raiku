import 'dart:typed_data';

import '../../../data/local_db.dart';
import '../../../services/face/face_policy.dart';
import '../../auth/data/account_rows.dart';
import '../../auth/data/mock_auth_repository.dart';
import '../../auth/domain/app_user.dart';
import '../../company/domain/work_schedule.dart';
import '../domain/attendance_record.dart';
import 'attendance_repository.dart';

/// Absensi di [LocalDb] (tabel `events`), terpisah per perusahaan.
class MockAttendanceRepository implements AttendanceRepository {
  /// Sama dengan pemeriksaan database: jam absen sesuai jadwal perusahaan,
  /// wajah wajib terdaftar dan cocok, dan selfie tidak boleh sama dengan
  /// absen sebelumnya.
  @override
  Future<ClockEvent> submit(
    ClockEvent event, {
    Uint8List? photo,
    List<double>? faceEmbedding,
  }) async {
    final db = await LocalDb.open();
    // Mode mock tidak punya server: jam absen dicek dengan waktu event.
    final blocked = companyById(
      db,
      event.companyId,
    ).schedule.blockReason(event.type, event.timestamp);
    if (blocked != null) throw AttendanceException(blocked);
    final reference = _reference(db);
    if (reference == null) {
      throw const AttendanceException(
        'Foto wajah kamu belum didaftarkan. Minta admin menambahkan foto '
        'wajah kamu di menu Karyawan.',
      );
    }
    if (faceEmbedding == null) {
      throw const AttendanceException('Absen harus disertai pencocokan wajah.');
    }
    final verdict = evaluateFace(faceEmbedding, reference);
    if (verdict is! FaceAccepted) throw AttendanceException(verdict.message);
    final events = db.table('events');
    final row = event.toRow()
      ..['id'] = events.length + 1
      ..['face_embedding'] = faceEmbedding
      ..['face_score'] = verdict.similarity;
    // Embedding wajah hanya disimpan selama FacePolicy.window.
    final cutoff = DateTime.now().subtract(FacePolicy.window);
    for (final r in events) {
      if (DateTime.parse(r['timestamp'] as String).isBefore(cutoff)) {
        r.remove('face_embedding');
      }
    }
    await db.save('events', events..add(row));
    return ClockEvent.fromRow(row);
  }

  @override
  Future<FaceReference?> myFaceReference() async =>
      _reference(await LocalDb.open());

  FaceReference? _reference(LocalDb db) {
    final email = db.getValue(MockAuthRepository.sessionKey);
    final account = email == null ? null : findAccount(db, email);
    final anchor = embeddingFromJson(account?['face']);
    if (account == null || anchor == null) return null;
    return FaceReference(
      anchor: anchor,
      since:
          DateTime.tryParse(account['face_updated_at'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      recent: [
        for (final r in db.table('events'))
          if (r['company_id'] == account['company_id'] &&
              r['employee_code'] == account['employee_code'])
            if (embeddingFromJson(r['face_embedding']) case final e?)
              FaceSample(
                e,
                DateTime.parse(r['timestamp'] as String),
                score: (r['face_score'] as num?)?.toDouble(),
              ),
      ],
    );
  }

  @override
  Future<List<ClockEvent>> eventsFor(
    String companyId,
    String employeeCode,
    DateTime day,
  ) async {
    final db = await LocalDb.open();
    return _eventsOn(
      db,
      companyId,
      day,
    ).where((e) => e.employeeCode == employeeCode).toList();
  }

  @override
  Future<List<AttendanceRow>> dailyReport(
    String companyId,
    DateTime day, {
    WorkSchedule schedule = const WorkSchedule(),
  }) async {
    final db = await LocalDb.open();
    final events = _eventsOn(db, companyId, day);
    final staff = db
        .table('accounts')
        .where(
          (r) =>
              r['company_id'] == companyId &&
              r['role'] == UserRole.user.name &&
              r['active'] == true,
        );
    return [
      for (final r in staff)
        AttendanceRow.summarize(
          employeeCode: r['employee_code'] as String,
          name: r['name'] as String,
          department: (r['department'] as String?) ?? '',
          day: day,
          schedule: schedule,
          events: events
              .where((e) => e.employeeCode == r['employee_code'])
              .toList(),
        ),
    ]..sort((a, b) => a.employeeCode.compareTo(b.employeeCode));
  }

  List<ClockEvent> _eventsOn(LocalDb db, String companyId, DateTime day) {
    return db
        .table('events')
        .where((r) => r['company_id'] == companyId)
        .map(ClockEvent.fromRow)
        .where((e) => _sameDay(e.timestamp, day))
        .toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
