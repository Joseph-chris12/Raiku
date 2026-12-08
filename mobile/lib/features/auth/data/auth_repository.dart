import '../domain/app_user.dart';

class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Kontrak autentikasi. Implementasi mock dipakai sekarang; implementasi
/// sungguhan (backend Raiku / Firebase / dll.) tinggal mengikuti kontrak ini.
abstract interface class AuthRepository {
  /// Pengguna dari sesi tersimpan, atau null bila belum login.
  Future<AppUser?> restoreSession();

  Future<AppUser> signIn({required String email, required String password});

  /// Buat perusahaan baru beserta akun admin-nya, lalu langsung login.
  Future<AppUser> registerCompany({
    required String companyName,
    required String adminName,
    required String email,
    required String password,
  });

  Future<void> signOut();
}
