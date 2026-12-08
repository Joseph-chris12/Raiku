import '../../../data/local_db.dart';
import '../../auth/data/account_rows.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/app_user.dart';

/// Karyawan (akun peran user) di dalam satu perusahaan. Dipakai admin.
abstract interface class MemberRepository {
  Future<List<AppUser>> members(String companyId);

  /// Daftarkan karyawan baru dengan kata sandi awal dari admin.
  Future<AppUser> addMember({
    required String companyId,
    required String name,
    required String email,
    required String password,
    String department = '',
  });

  Future<void> setActive(String companyId, String email, bool active);
}

class MockMemberRepository implements MemberRepository {
  @override
  Future<List<AppUser>> members(String companyId) async {
    final db = await LocalDb.open();
    final company = companyById(db, companyId);
    return [
      for (final row in db.table('accounts'))
        if (row['company_id'] == companyId && row['role'] == UserRole.user.name)
          accountFromRow(db, row, company: company),
    ]..sort((a, b) => a.employeeCode!.compareTo(b.employeeCode!));
  }

  @override
  Future<AppUser> addMember({
    required String companyId,
    required String name,
    required String email,
    required String password,
    String department = '',
  }) async {
    final db = await LocalDb.open();
    final normalized = normalizeEmail(email);
    if (findAccount(db, normalized) != null) {
      throw const AuthException('Email ini sudah dipakai akun lain.');
    }

    final accounts = db.table('accounts');
    final taken = accounts
        .where(
          (r) => r['company_id'] == companyId && r['employee_code'] != null,
        )
        .length;
    final salt = newSalt();
    final row = <String, dynamic>{
      'email': normalized,
      'password_hash': hashPassword(password, salt),
      'salt': salt,
      'name': name.trim(),
      'role': UserRole.user.name,
      'company_id': companyId,
      'employee_code': 'E${(taken + 1).toString().padLeft(3, '0')}',
      'department': department.trim(),
      'active': true,
    };
    await db.save('accounts', accounts..add(row));
    return accountFromRow(db, row);
  }

  @override
  Future<void> setActive(String companyId, String email, bool active) async {
    final db = await LocalDb.open();
    final accounts = db.table('accounts');
    final row = accounts.firstWhere(
      (r) =>
          r['company_id'] == companyId && r['email'] == normalizeEmail(email),
    );
    row['active'] = active;
    await db.save('accounts', accounts);
  }
}
