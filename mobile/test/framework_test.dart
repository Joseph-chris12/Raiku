import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raiku_absen/data/local_db.dart';
import 'package:raiku_absen/features/attendance/data/mock_attendance_repository.dart';
import 'package:raiku_absen/features/attendance/domain/attendance_record.dart';
import 'package:raiku_absen/features/auth/application/auth_controller.dart';
import 'package:raiku_absen/features/auth/data/auth_repository.dart';
import 'package:raiku_absen/features/auth/data/mock_auth_repository.dart';
import 'package:raiku_absen/features/auth/domain/app_user.dart';
import 'package:raiku_absen/features/company/data/member_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _pw = 'rahasia123';
final _face = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);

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
          facePhoto: _face,
        );
        final b = await members.addMember(
          companyId: admin.company.id,
          name: 'Budi',
          email: 'budi@maju.test',
          password: _pw,
          facePhoto: _face,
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

    test('face photo is stored and readable by the employee', () async {
      final admin = await newCompany('PT Maju', 'admin@maju.test');
      final ani = await members.addMember(
        companyId: admin.company.id,
        name: 'Ani',
        email: 'ani@maju.test',
        password: _pw,
        facePhoto: _face,
      );
      expect(ani.hasFace, isTrue);
      await auth.signIn(email: 'ani@maju.test', password: _pw);
      expect(await MockAttendanceRepository().myFacePhoto(), _face);

      final replaced = Uint8List.fromList([0xff, 0xd8, 1, 0xff, 0xd9]);
      await members.setFace(ani, replaced);
      expect(await MockAttendanceRepository().myFacePhoto(), replaced);
    });

    test('a deactivated user cannot sign in', () async {
      final admin = await newCompany('PT Maju', 'admin@maju.test');
      await members.addMember(
        companyId: admin.company.id,
        name: 'Ani',
        email: 'ani@maju.test',
        password: _pw,
        facePhoto: _face,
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
        facePhoto: _face,
      );
      final j = await members.addMember(
        companyId: jaya.company.id,
        name: 'Joko',
        email: 'joko@jaya.test',
        password: _pw,
        facePhoto: _face,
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
        facePhoto: _face,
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
      for (final e in events) {
        await repo.submit(e);
      }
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
}
