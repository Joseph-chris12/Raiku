import 'dart:typed_data';

import '../../../data/local_db.dart';
import '../../auth/domain/app_user.dart';
import '../domain/attendance_record.dart';
import 'attendance_repository.dart';

/// Absensi di [LocalDb] (tabel `events`), terpisah per perusahaan.
class MockAttendanceRepository implements AttendanceRepository {
  @override
  Future<ClockEvent> submit(ClockEvent event, {Uint8List? photo}) async {
    final db = await LocalDb.open();
    await db.save('events', db.table('events')..add(event.toRow()));
    return event;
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
    DateTime day,
  ) async {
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
