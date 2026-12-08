import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../../core/config/app_config.dart';
import '../data/auth_repository.dart';
import '../data/mock_auth_repository.dart';
import '../data/supabase_auth_repository.dart';
import '../domain/app_user.dart';

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AppConfig.useMock
      ? MockAuthRepository()
      : SupabaseAuthRepository(Supabase.instance.client),
);

enum AuthStatus { unknown, signedOut, signedIn }

@immutable
class AuthState {
  const AuthState._(this.status, this.user);
  const AuthState.unknown() : this._(AuthStatus.unknown, null);
  const AuthState.signedOut() : this._(AuthStatus.signedOut, null);
  const AuthState.signedIn(AppUser user) : this._(AuthStatus.signedIn, user);

  final AuthStatus status;
  final AppUser? user;
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

class AuthController extends Notifier<AuthState> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    _restore();
    return const AuthState.unknown();
  }

  Future<void> _restore() async {
    try {
      final user = await _repo.restoreSession();
      state = user == null
          ? const AuthState.signedOut()
          : AuthState.signedIn(user);
    } catch (_) {
      // Mis. offline saat aplikasi dibuka: tampilkan halaman masuk, sesi
      // tersimpan tetap ada untuk dicoba lagi nanti.
      if (state.status == AuthStatus.unknown) {
        state = const AuthState.signedOut();
      }
    }
  }

  /// Melempar [AuthException] bila gagal; halaman menampilkan pesannya.
  Future<void> signIn(String email, String password) async {
    final user = await _repo.signIn(email: email, password: password);
    state = AuthState.signedIn(user);
  }

  Future<void> registerCompany({
    required String companyName,
    required String adminName,
    required String email,
    required String password,
  }) async {
    final user = await _repo.registerCompany(
      companyName: companyName,
      adminName: adminName,
      email: email,
      password: password,
    );
    state = AuthState.signedIn(user);
  }

  /// Muat ulang akun yang sedang login, mis. setelah admin mengubah
  /// pengaturan perusahaan. Bila gagal (offline), data lama tetap dipakai.
  Future<void> reload() => _restore();

  Future<void> signOut() async {
    await _repo.signOut();
    state = const AuthState.signedOut();
  }
}
