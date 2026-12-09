import '../../../data/local_db.dart';
import '../../company/domain/office_location.dart';
import '../../company/domain/work_schedule.dart';
import '../domain/app_user.dart';

/// Helper bersama untuk tabel `accounts` di [LocalDb].

String normalizeEmail(String email) => email.trim().toLowerCase();

Map<String, dynamic>? findAccount(LocalDb db, String email) {
  final normalized = normalizeEmail(email);
  for (final row in db.table('accounts')) {
    if (row['email'] == normalized) return row;
  }
  return null;
}

Company companyById(LocalDb db, String id) {
  final row = db.table('companies').firstWhere((c) => c['id'] == id);
  return Company(
    id: id,
    name: row['name'] as String,
    office: OfficeLocation.fromRow(row['office']),
    schedule: WorkSchedule.fromRow(
      (row['schedule'] as Map?)?.cast<String, dynamic>(),
    ),
  );
}

AppUser accountFromRow(
  LocalDb db,
  Map<String, dynamic> row, {
  Company? company,
}) {
  return AppUser(
    email: row['email'] as String,
    name: row['name'] as String,
    role: UserRole.values.byName(row['role'] as String),
    company: company ?? companyById(db, row['company_id'] as String),
    employeeCode: row['employee_code'] as String?,
    department: (row['department'] as String?) ?? '',
    active: row['active'] == true,
    hasFace: row['face'] is List,
  );
}
