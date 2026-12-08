import '../../../data/local_db.dart';
import '../../auth/domain/app_user.dart';
import '../domain/attendance_record.dart';
import 'attendance_repository.dart';

/// Absensi di [LocalDb] (tabel `events`), terpisah per perusahaan.
class MockAttendanceRepository implements AttendanceRepository {
  /// Batas telat, sama dengan default `late_after` di config Raiku.
  static const _lateHour = 9, _lateMinute = 15;

  @override
  Future<ClockEvent> submit(ClockEvent event) async {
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
        _rowFor(
          r['employee_code'] as String,
          r['name'] as String,
          (r['department'] as String?) ?? '',
          day,
          events.where((e) => e.employeeCode == r['employee_code']).toList(),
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

  AttendanceRow _rowFor(
    String code,
    String name,
    String dept,
    DateTime day,
    List<ClockEvent> events,
  ) {
    final ins = events.where((e) => e.type == ClockType.clockIn);
    final outs = events.where((e) => e.type == ClockType.clockOut);
    final clockIn = ins.isEmpty ? null : ins.first.timestamp;
    final clockOut = outs.isEmpty ? null : outs.last.timestamp;

    final DayStatus status;
    if (clockIn == null) {
      status = DayStatus.absent;
    } else if (clockOut == null) {
      status = DayStatus.incomplete;
    } else {
      final cutoff = DateTime(
        day.year,
        day.month,
        day.day,
        _lateHour,
        _lateMinute,
      );
      status = clockIn.isAfter(cutoff) ? DayStatus.late : DayStatus.present;
    }
    return AttendanceRow(
      employeeCode: code,
      name: name,
      department: dept,
      status: status,
      clockIn: clockIn,
      clockOut: clockOut,
    );
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
