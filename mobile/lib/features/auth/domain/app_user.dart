enum UserRole { admin, user }

class Company {
  const Company({required this.id, required this.name});
  final String id;
  final String name;
}

/// Akun di dalam satu perusahaan: admin yang mendaftarkan perusahaan, atau
/// karyawan yang didaftarkan admin.
class AppUser {
  const AppUser({
    required this.email,
    required this.name,
    required this.role,
    required this.company,
    this.employeeCode,
    this.department = '',
    this.active = true,
  });

  final String email;
  final String name;
  final UserRole role;
  final Company company;

  /// Kode karyawan per perusahaan (E001, E002, ...). Admin tidak punya.
  final String? employeeCode;
  final String department;

  /// Karyawan nonaktif tidak bisa login.
  final bool active;

  bool get isAdmin => role == UserRole.admin;
}
