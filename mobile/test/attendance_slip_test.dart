import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:raiku_absen/features/attendance/domain/attendance_record.dart';
import 'package:raiku_absen/features/attendance/presentation/attendance_slip_page.dart';
import 'package:raiku_absen/features/company/domain/work_schedule.dart';

ClockEvent _event({int id = 42, ClockType type = ClockType.clockIn}) =>
    ClockEvent(
      id: id,
      companyId: 'c1',
      employeeCode: 'E001',
      type: type,
      // 01:03:12 UTC = 08:03:12 WIB.
      timestamp: DateTime.utc(2026, 12, 8, 1, 3, 12),
      latitude: -6.2,
      longitude: 106.8,
      distanceMeters: 42.4,
      faceScore: 0.9423,
    );

void main() {
  setUpAll(() => initializeDateFormatting('id'));

  test('shortName keeps the first name and the last initial', () {
    expect(shortName('Takka Wijaya'), 'TAKKA W.');
    expect(shortName('  ani  '), 'ANI');
    expect(shortName('Budi Santoso Putra'), 'BUDI P.');
  });

  test('slipCode is stable per event and uses the office date', () {
    const s = WorkSchedule();
    final e = _event();
    final code = slipCode(e, s.officeTime(e.timestamp));
    expect(code, matches(RegExp(r'^RK-[0-9A-F]{5}-20261208$')));
    expect(slipCode(e, s.officeTime(e.timestamp)), code);
    expect(slipCode(_event(id: 43), s.officeTime(e.timestamp)), isNot(code));
  });

  testWidgets('slip shows server time in office zone, distance and score', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AttendanceSlip(
              event: _event(),
              name: 'Takka Wijaya',
              schedule: const WorkSchedule(),
            ),
          ),
        ),
      ),
    );
    expect(find.text('TERCATAT · 08:03:12'), findsOneWidget);
    expect(find.text('08 DES 2026'), findsOneWidget);
    expect(find.text('TAKKA W.'), findsOneWidget);
    expect(find.text('MASUK (WIB)'), findsOneWidget);
    expect(find.text('42 M DARI KANTOR'), findsOneWidget);
    expect(find.text('94.2%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late clock-in and clock-out are labelled', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Widget slip(ClockEvent e) => MaterialApp(
      home: SingleChildScrollView(
        child: AttendanceSlip(
          event: e,
          name: 'Ani',
          // Batas telat 08.00 → masuk 08.03 telat.
          schedule: const WorkSchedule(lateAfter: 8 * 60),
        ),
      ),
    );
    await tester.pumpWidget(slip(_event()));
    expect(find.text('MASUK · TELAT (WIB)'), findsOneWidget);
    await tester.pumpWidget(slip(_event(type: ClockType.clockOut)));
    expect(find.text('PULANG (WIB)'), findsOneWidget);
  });
}
