import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../data/auth_repository.dart';
import '../data/mock_auth_repository.dart';
import '../domain/app_user.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (AppConfig.useMock) return MockAuthRepository();
  // TODO: ganti dengan implementasi backend sungguhan.
  return MockAuthRepository();
});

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
    final user = await _repo.restoreSession();
    state = user == null
        ? const AuthState.signedOut()
        : AuthState.signedIn(user);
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
  /// pengaturan perusahaan.
  Future<void> reload() => _restore();

  Future<void> signOut() async {
    await _repo.signOut();
    state = const AuthState.signedOut();
  }
}
