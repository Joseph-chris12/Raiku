import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raiku_absen/data/local_db.dart';
import 'package:raiku_absen/features/attendance/data/mock_attendance_repository.dart';
import 'package:raiku_absen/features/attendance/domain/attendance_record.dart';
import 'package:raiku_absen/features/auth/application/auth_controller.dart';
import 'package:raiku_absen/features/auth/data/auth_repository.dart';
import 'package:raiku_absen/features/auth/data/mock_auth_repository.dart';
import 'package:raiku_absen/features/auth/domain/app_user.dart';
import 'package:raiku_absen/features/company/data/company_repository.dart';
import 'package:raiku_absen/features/company/data/member_repository.dart';
import 'package:raiku_absen/features/company/domain/work_schedule.dart';
import 'package:raiku_absen/features/attendance/data/attendance_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _pw = 'rahasia123';
final _face = _vec(1);

/// Hari ini pukul [hour] WIB, apa pun zona waktu mesin yang menjalankan test.
DateTime _todayWib(int hour) {
  final wib = DateTime.now().toUtc().add(const Duration(hours: 7));
  return DateTime.utc(wib.year, wib.month, wib.day, hour - 7).toLocal();
}

/// Embedding acak (bukan wajah sungguhan) untuk menguji aturan pencocokan.
List<double> _vec(int seed) {
  final r = Random(seed);
  return List.generate(512, (_) => r.nextDouble() * 2 - 1);
}

/// Campuran [a] dan [b]: makin besar [w], makin mirip [b].
List<double> _blend(List<double> a, List<double> b, double w) => [
  for (var i = 0; i < a.length; i++) a[i] * (1 - w) + b[i] * w,
];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocalDb.resetForTest();
  });

  final auth = MockAuthRepository();
  final members = MockMemberRepository();

  Future<AppUser> newCompany(String name, String email) => auth.registerCompany(
    companyName: name,
    adminName: 'Admin $name',
    email: email,
    password: _pw,
  );

  group('registerCompany', () {
    test('creates an admin who is signed in and restored', () async {
      final admin = await newCompany('PT Maju', 'Admin@Maju.test');
      expect(admin.role, UserRole.admin);
      expect(admin.email, 'admin@maju.test');
      expect(admin.company.name, 'PT Maju');
      expect((await auth.restoreSession())?.company.id, admin.company.id);
    });

    test('rejects an email that is already registered', () async {
      await newCompany('PT Maju', 'admin@maju.test');
      expect(
        newCompany('PT Lain', 'admin@maju.test'),
        throwsA(isA<AuthException>()),
      );
    });

    test('does not store the plain password', () async {
      await newCompany('PT Maju', 'admin@maju.test');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('db.accounts'), isNot(contains(_pw)));
    });
  });

  group('members', () {
    test(
      'admin adds users with sequential codes who can then sign in',
      () async {
        final admin = await newCompany('PT Maju', 'admin@maju.test');
        final a = await members.addMember(
          companyId: admin.company.id,
          name: 'Ani',
          email: 'ani@maju.test',
          password: _pw,
          faceEmbedding: _face,
        );
        final b = await members.addMember(
          companyId: admin.company.id,
          name: 'Budi',
          email: 'budi@maju.test',
          password: _pw,
          faceEmbedding: _face,
        );
        expect([a.employeeCode, b.employeeCode], ['E001', 'E002']);

        final signedIn = await auth.signIn(
          email: 'ani@maju.test',
          password: _pw,
        );
        expect(signedIn.role, UserRole.user);
        expect(signedIn.company.id, admin.company.id);
      },
    );

    test('face is stored as an embedding readable by the employee', () async {
      final admin = await newCompany('PT Maju', 'admin@maju.test');
      final ani = await members.addMember(
        companyId: admin.company.id,
        name: 'Ani',
        email: 'ani@maju.test',
        password: _pw,
        faceEmbedding: _face,
      );
      expect(ani.hasFace, isTrue);
      await auth.signIn(email: 'ani@maju.test', password: _pw);
      expect(
        (await MockAttendanceRepository().myFaceReference())!.anchor,
        _face,
      );

      await members.setFace(ani, _vec(2));
      expect(
        (await MockAttendanceRepository().myFaceReference())!.anchor,
        _vec(2),
      );
    });

    test('a deactivated user cannot sign in', () async {
      final admin = await newCompany('PT Maju', 'admin@maju.test');
      await members.addMember(
        companyId: admin.company.id,
        name: 'Ani',
        email: 'ani@maju.test',
        password: _pw,
        faceEmbedding: _face,
      );
      await members.setActive(admin.company.id, 'ani@maju.test', false);
      expect(
        auth.signIn(email: 'ani@maju.test', password: _pw),
        throwsA(isA<AuthException>()),
      );
    });

    test('companies only see their own members', () async {
      final maju = await newCompany('PT Maju', 'admin@maju.test');
      final jaya = await newCompany('CV Jaya', 'admin@jaya.test');
      await members.addMember(
        companyId: maju.company.id,
        name: 'Ani',
        email: 'ani@maju.test',
        password: _pw,
        faceEmbedding: _face,
      );
      final j = await members.addMember(
        companyId: jaya.company.id,
        name: 'Joko',
        email: 'joko@jaya.test',
        password: _pw,
        faceEmbedding: _face,
      );

      expect(j.employeeCode, 'E001', reason: 'codes are numbered per company');
      expect((await members.members(maju.company.id)).map((m) => m.name), [
        'Ani',
      ]);
      expect((await members.members(jaya.company.id)).map((m) => m.name), [
        'Joko',
      ]);
    });
  });

  test(
    'AuthController: unknown → signed out → signed in after registering',
    () async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(MockAuthRepository()),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(authControllerProvider).status, AuthStatus.unknown);
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(authControllerProvider).status,
        AuthStatus.signedOut,
      );

      await container
          .read(authControllerProvider.notifier)
          .registerCompany(
            companyName: 'PT Maju',
            adminName: 'Ina',
            email: 'ina@maju.test',
            password: _pw,
          );
      expect(container.read(authControllerProvider).user?.isAdmin, isTrue);
    },
  );

  group('MockAttendanceRepository.dailyReport', () {
    final day = DateTime(2026, 12, 8);
    late String companyId;

    setUp(() async {
      companyId = (await newCompany('PT Maju', 'admin@maju.test')).company.id;
      await members.addMember(
        companyId: companyId,
        name: 'Ani',
        email: 'ani@maju.test',
        password: _pw,
        faceEmbedding: _face,
      );
    });

    ClockEvent ev(String company, ClockType type, int h, int m) => ClockEvent(
      companyId: company,
      employeeCode: 'E001',
      type: type,
      timestamp: DateTime(2026, 12, 8, h, m),
      latitude: 0,
      longitude: 0,
      distanceMeters: 10,
    );

    Future<DayStatus> statusAfter(List<ClockEvent> events) async {
      final repo = MockAttendanceRepository();
      final db = await LocalDb.open();
      await db.save(
        'events',
        db.table('events')..addAll(events.map((e) => e.toRow())),
      );
      final rows = await repo.dailyReport(companyId, day);
      return rows.single.status;
    }

    test('absent with no events', () async {
      expect(await statusAfter([]), DayStatus.absent);
    });
    test('incomplete with clock-in only', () async {
      expect(
        await statusAfter([ev(companyId, ClockType.clockIn, 8, 0)]),
        DayStatus.incomplete,
      );
    });
    test('present before the late cutoff', () async {
      expect(
        await statusAfter([
          ev(companyId, ClockType.clockIn, 9, 0),
          ev(companyId, ClockType.clockOut, 17, 0),
        ]),
        DayStatus.present,
      );
    });
    test('late after the cutoff', () async {
      expect(
        await statusAfter([
          ev(companyId, ClockType.clockIn, 9, 30),
          ev(companyId, ClockType.clockOut, 17, 0),
        ]),
        DayStatus.late,
      );
    });
    test('another company\'s E001 does not count', () async {
      expect(
        await statusAfter([ev('other-company', ClockType.clockIn, 8, 0)]),
        DayStatus.absent,
      );
    });
  });

  group('face check at clock-in (mock, same rules as the database)', () {
    late MockAttendanceRepository repo;
    late String companyId;
    var minute = 0;

    setUp(() async {
      final admin = await newCompany('PT Maju', 'admin@maju.test');
      companyId = admin.company.id;
      await members.addMember(
        companyId: companyId,
        name: 'Ani',
        email: 'ani@maju.test',
        password: _pw,
        faceEmbedding: _face,
      );
      await auth.signIn(email: 'ani@maju.test', password: _pw);
      repo = MockAttendanceRepository();
    });

    Future<ClockEvent> clock(List<double>? face) => repo.submit(
      ClockEvent(
        companyId: companyId,
        employeeCode: 'E001',
        type: ClockType.clockIn,
        // Pukul 08.00 WIB hari ini (setelah absen masuk dibuka 05.00).
        timestamp: _todayWib(8).add(Duration(minutes: minute++)),
        latitude: 0,
        longitude: 0,
        distanceMeters: 5,
      ),
      faceEmbedding: face,
    );

    test('accepts a new selfie of the same person', () async {
      await clock(_blend(_face, _vec(10), 0.4));
    });

    test('rejects someone else and a missing face check', () async {
      expect(clock(_vec(99)), throwsA(isA<AttendanceException>()));
      expect(clock(null), throwsA(isA<AttendanceException>()));
    });

    test('rejects reusing the previous selfie, even slightly edited', () async {
      final selfie = _blend(_face, _vec(10), 0.4);
      await clock(selfie);
      await expectLater(
        clock(_blend(selfie, _vec(11), 0.05)),
        throwsA(
          isA<AttendanceException>().having(
            (e) => e.message,
            'message',
            contains('sama dengan absen sebelumnya'),
          ),
        ),
      );
      await clock(_blend(_face, _vec(12), 0.4)); // selfie baru: diterima
    });
  });

  group('work schedule (mock, same rules as the database)', () {
    test(
      'admin sets the schedule; clock-in/out before it is rejected',
      () async {
        final admin = await newCompany('PT Maju', 'admin@maju.test');
        await members.addMember(
          companyId: admin.company.id,
          name: 'Ani',
          email: 'ani@maju.test',
          password: _pw,
          faceEmbedding: _face,
        );
        await MockCompanyRepository().setSchedule(
          admin.company.id,
          const WorkSchedule(
            clockInFrom: 7 * 60,
            lateAfter: 8 * 60,
            clockOutFrom: 16 * 60 + 30,
          ),
        );
        final ani = await auth.signIn(email: 'ani@maju.test', password: _pw);
        expect(ani.company.schedule.clockOutFrom, 16 * 60 + 30);

        final repo = MockAttendanceRepository();
        Future<ClockEvent> clock(ClockType type, int hour, int seed) =>
            repo.submit(
              ClockEvent(
                companyId: admin.company.id,
                employeeCode: 'E001',
                type: type,
                timestamp: _todayWib(hour),
                latitude: 0,
                longitude: 0,
                distanceMeters: 5,
              ),
              faceEmbedding: _blend(_face, _vec(seed), 0.4),
            );

        await expectLater(
          clock(ClockType.clockIn, 6, 20),
          throwsA(
            isA<AttendanceException>().having(
              (e) => e.message,
              'message',
              contains('Absen masuk baru bisa mulai pukul 07.00 WIB'),
            ),
          ),
        );
        await clock(ClockType.clockIn, 9, 21);
        expect(
          clock(ClockType.clockOut, 15, 22),
          throwsA(isA<AttendanceException>()),
        );
      },
    );
  });
}
