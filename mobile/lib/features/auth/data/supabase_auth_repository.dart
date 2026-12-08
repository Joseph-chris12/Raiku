import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../data/supabase/supabase_rows.dart';
import '../domain/app_user.dart';
import 'account_rows.dart' show normalizeEmail;
import 'auth_repository.dart';

/// Login lewat Supabase Auth; profil dan perusahaan dari tabel `profiles`.
/// Perusahaan baru dibuat oleh Edge Function `register-company`.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._db);
  final sb.SupabaseClient _db;

  static const _inactive = AuthException(
    'Akun ini dinonaktifkan. Hubungi admin perusahaan.',
  );

  /// Profil + perusahaan akun yang sedang login. Melempar [AuthException]
  /// bila akun tidak terhubung ke perusahaan atau dinonaktifkan.
  Future<AppUser> _currentUser() async {
    final uid = _db.auth.currentUser!.id;
    final row = await _db
        .from('profiles')
        .select(profileWithCompany)
        .eq('user_id', uid)
        .maybeSingle();
    if (row == null) {
      throw const AuthException(
        'Akun ini belum terhubung ke perusahaan mana pun.',
      );
    }
    // Akun nonaktif masih bisa membaca profilnya, tapi tidak perusahaannya.
    if (row['active'] != true || row['companies'] == null) throw _inactive;
    return userFromRow(row);
  }

  @override
  Future<AppUser?> restoreSession() async {
    if (_db.auth.currentUser == null) return null;
    try {
      return await _currentUser();
    } on AuthException {
      await _db.auth.signOut();
      return null;
    } on sb.AuthException {
      // Sesi kedaluwarsa / dicabut.
      await _db.auth.signOut();
      return null;
    }
  }

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    try {
      await _db.auth.signInWithPassword(
        email: normalizeEmail(email),
        password: password,
      );
    } on sb.AuthException catch (e) {
      if (isNetworkError(e)) throw const AuthException(networkMessage);
      if (e.code == 'invalid_credentials' || e.statusCode == '400') {
        throw const AuthException('Email atau kata sandi salah.');
      }
      throw AuthException(e.message);
    } catch (e) {
      if (isNetworkError(e)) throw const AuthException(networkMessage);
      rethrow;
    }
    try {
      return await _currentUser();
    } on AuthException {
      await _db.auth.signOut();
      rethrow;
    }
  }

  @override
  Future<AppUser> registerCompany({
    required String companyName,
    required String adminName,
    required String email,
    required String password,
  }) async {
    try {
      await _db.functions.invoke(
        'register-company',
        body: {
          'company_name': companyName.trim(),
          'admin_name': adminName.trim(),
          'email': normalizeEmail(email),
          'password': password,
        },
      );
    } on sb.FunctionException catch (e) {
      throw AuthException(
        functionError(e) ?? 'Gagal mendaftar (${e.status}). Coba lagi.',
      );
    } catch (e) {
      if (isNetworkError(e)) throw const AuthException(networkMessage);
      rethrow;
    }
    return signIn(email: email, password: password);
  }

  @override
  Future<void> signOut() => _db.auth.signOut();
}
