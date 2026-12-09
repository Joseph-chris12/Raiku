import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../../core/config/app_config.dart';
import '../../auth/application/auth_controller.dart';
import '../data/attendance_repository.dart';
import '../data/mock_attendance_repository.dart';
import '../data/supabase_attendance_repository.dart';
import '../domain/attendance_record.dart';

final attendanceRepositoryProvider = Provider<AttendanceRepository>((ref) {
  return AppConfig.useMock
      ? MockAttendanceRepository()
      : SupabaseAttendanceRepository(Supabase.instance.client);
});

/// Riwayat absen hari ini milik pengguna yang sedang login.
final myTodayEventsProvider = FutureProvider.autoDispose<List<ClockEvent>>((
  ref,
) async {
  final user = ref.watch(authControllerProvider).user;
  final code = user?.employeeCode;
  if (user == null || code == null) return const [];
  return ref
      .watch(attendanceRepositoryProvider)
      .eventsFor(user.company.id, code, DateTime.now());
});

/// Rekap harian perusahaan admin yang sedang login, per tanggal.
final dailyReportProvider = FutureProvider.autoDispose
    .family<List<AttendanceRow>, DateTime>((ref, day) {
      final company = ref.watch(authControllerProvider).user?.company;
      if (company == null) return const [];
      return ref
          .watch(attendanceRepositoryProvider)
          .dailyReport(company.id, day, schedule: company.schedule);
    });
