import 'package:flutter_test/flutter_test.dart';
import 'package:raiku_absen/features/attendance/domain/attendance_record.dart';
import 'package:raiku_absen/features/company/domain/work_schedule.dart';

void main() {
  const s = WorkSchedule(); // 05.00 / 09.15 / 17.00 WIB
  DateTime wib(int h, int m) => DateTime.utc(2026, 12, 9, h - 7, m);

  test('jam dibandingkan dalam waktu kantor, bukan zona HP', () {
    expect(s.minuteOfDay(wib(9, 15)), 9 * 60 + 15);
    const wit = WorkSchedule(zone: OfficeZone.wit);
    expect(wit.minuteOfDay(wib(9, 15)), 11 * 60 + 15);
  });

  test('absen sebelum jamnya ditolak dengan pesan jelas', () {
    expect(
      s.blockReason(ClockType.clockIn, wib(4, 30)),
      'Absen masuk baru bisa mulai pukul 05.00 WIB (sekarang 04.30 WIB).',
    );
    expect(s.blockReason(ClockType.clockIn, wib(5, 0)), isNull);
    expect(
      s.blockReason(ClockType.clockOut, wib(16, 59)),
      contains('Absen pulang baru bisa mulai pukul 17.00 WIB'),
    );
    expect(s.blockReason(ClockType.clockOut, wib(17, 0)), isNull);
  });

  test('telat setelah batas jam masuk', () {
    expect(s.isLate(wib(9, 15)), isFalse);
    expect(s.isLate(wib(9, 16)), isTrue);
  });

  test('urutan jam harus masuk ≤ telat < pulang', () {
    expect(s.isValid, isTrue);
    expect(const WorkSchedule(lateAfter: 4 * 60).isValid, isFalse);
    expect(const WorkSchedule(clockOutFrom: 9 * 60).isValid, isFalse);
  });

  test('baris database', () {
    final row = const WorkSchedule(
      clockInFrom: 6 * 60 + 30,
      zone: OfficeZone.wita,
    ).toRow();
    expect(row['clock_in_from'], '06:30');
    final back = WorkSchedule.fromRow({...row, 'clock_in_from': '06:30:00'});
    expect(back.clockInFrom, 6 * 60 + 30);
    expect(back.zone, OfficeZone.wita);
    expect(WorkSchedule.fromRow(null).lateAfter, 9 * 60 + 15);
  });
}
