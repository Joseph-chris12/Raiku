import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/presentation/admin_home_page.dart';
import '../../features/attendance/domain/attendance_record.dart';
import '../../features/attendance/presentation/clock_capture_page.dart';
import '../../features/attendance/presentation/user_home_page.dart';
import '../../features/auth/application/auth_controller.dart';
import '../../features/auth/domain/app_user.dart';
import '../../features/auth/presentation/login_page.dart';
import '../../features/auth/presentation/register_company_page.dart';
import '../../features/auth/presentation/welcome_page.dart';
import '../../features/company/presentation/add_member_page.dart';
import '../../features/company/presentation/office_settings_page.dart';
import '../../features/company/presentation/work_schedule_page.dart';

const _publicRoutes = {'/welcome', '/login', '/register'};

/// Rute dijaga oleh status login dan peran: admin hanya ke /admin,
/// karyawan hanya ke /user.
final routerProvider = Provider<GoRouter>((ref) {
  // Router hanya perlu refresh bila status login / akun / peran berubah.
  // Detail lain (mis. lokasi kantor dimuat ulang) tidak boleh membangun ulang
  // tumpukan halaman, nanti halaman yang sedang dibuka ikut ter-reset.
  final authChanges = _AuthListenable(ref.read(authControllerProvider));
  ref.listen(authControllerProvider, (_, next) => authChanges.update(next));
  ref.onDispose(authChanges.dispose);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: authChanges,
    redirect: (context, state) {
      final auth = authChanges.value;
      final loc = state.matchedLocation;

      if (auth.status == AuthStatus.unknown) {
        return loc == '/splash' ? null : '/splash';
      }
      if (auth.status == AuthStatus.signedOut) {
        return _publicRoutes.contains(loc) ? null : '/welcome';
      }

      final home = auth.user!.role == UserRole.admin ? '/admin' : '/user';
      return loc.startsWith(home) ? null : home;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (_, _) =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomePage()),
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(
        path: '/register',
        builder: (_, _) => const RegisterCompanyPage(),
      ),
      GoRoute(
        path: '/user',
        builder: (_, _) => const UserHomePage(),
        routes: [
          GoRoute(
            path: 'clock',
            builder: (_, state) => ClockCapturePage(
              type: state.extra as ClockType? ?? ClockType.clockIn,
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/admin',
        builder: (_, _) => const AdminHomePage(),
        routes: [
          GoRoute(
            path: 'members/new',
            builder: (_, _) => const AddMemberPage(),
          ),
          GoRoute(
            path: 'settings/office',
            builder: (_, _) => const OfficeSettingsPage(),
          ),
          GoRoute(
            path: 'settings/schedule',
            builder: (_, _) => const WorkSchedulePage(),
          ),
        ],
      ),
    ],
  );
});

class _AuthListenable extends ChangeNotifier {
  _AuthListenable(this.value);
  AuthState value;

  static Object? _key(AuthState s) =>
      (s.status, s.user?.email, s.user?.role, s.user?.company.id);

  void update(AuthState next) {
    final changed = _key(next) != _key(value);
    value = next;
    if (changed) notifyListeners();
  }
}
