import '../../company/domain/office_location.dart';

enum UserRole { admin, user }

class Company {
  const Company({required this.id, required this.name, this.office});
  final String id;
  final String name;

  /// Lokasi kantor untuk absen. null = admin belum mengaturnya.
  final OfficeLocation? office;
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
    this.hasFace = false,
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

  /// Sudah punya foto wajah terdaftar (untuk dicocokkan saat absen).
  final bool hasFace;

  bool get isAdmin => role == UserRole.admin;
}
