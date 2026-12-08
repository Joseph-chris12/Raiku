import '../../../data/local_db.dart';
import '../domain/app_user.dart';
import 'account_rows.dart';
import 'auth_repository.dart';

class MockAuthRepository implements AuthRepository {
  static const _sessionKey = 'session_email';

  @override
  Future<AppUser?> restoreSession() async {
    final db = await LocalDb.open();
    final email = db.getValue(_sessionKey);
    if (email == null) return null;
    final row = findAccount(db, email);
    if (row == null || row['active'] != true) {
      await db.setValue(_sessionKey, null);
      return null;
    }
    return accountFromRow(db, row);
  }

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    final db = await LocalDb.open();
    final row = findAccount(db, email);
    if (row == null ||
        hashPassword(password, row['salt'] as String) != row['password_hash']) {
      throw const AuthException('Email atau kata sandi salah.');
    }
    if (row['active'] != true) {
      throw const AuthException(
        'Akun ini dinonaktifkan. Hubungi admin perusahaan.',
      );
    }
    await db.setValue(_sessionKey, row['email'] as String);
    return accountFromRow(db, row);
  }

  @override
  Future<AppUser> registerCompany({
    required String companyName,
    required String adminName,
    required String email,
    required String password,
  }) async {
    final db = await LocalDb.open();
    final normalized = normalizeEmail(email);
    if (findAccount(db, normalized) != null) {
      throw const AuthException('Email ini sudah terdaftar. Silakan masuk.');
    }

    final companyId = newId();
    final companies = db.table('companies')
      ..add({
        'id': companyId,
        'name': companyName.trim(),
        'created_at': DateTime.now().toIso8601String(),
      });
    await db.save('companies', companies);

    final salt = newSalt();
    final row = <String, dynamic>{
      'email': normalized,
      'password_hash': hashPassword(password, salt),
      'salt': salt,
      'name': adminName.trim(),
      'role': UserRole.admin.name,
      'company_id': companyId,
      'employee_code': null,
      'department': '',
      'active': true,
    };
    await db.save('accounts', db.table('accounts')..add(row));
    await db.setValue(_sessionKey, normalized);
    return accountFromRow(db, row);
  }

  @override
  Future<void> signOut() async {
    final db = await LocalDb.open();
    await db.setValue(_sessionKey, null);
  }
}
