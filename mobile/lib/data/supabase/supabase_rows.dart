import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/domain/app_user.dart';
import '../../features/company/domain/office_location.dart';
import '../../features/company/domain/work_schedule.dart';

/// Konversi baris tabel Supabase (`companies`, `profiles`) ke model aplikasi.

/// Kolom untuk memuat profil beserta perusahaannya dalam satu query.
const profileWithCompany = '*, companies(*)';

Company companyFromRow(Map<String, dynamic> r) {
  final lat = r['office_lat'] as num?;
  final lng = r['office_lng'] as num?;
  return Company(
    id: r['id'] as String,
    name: r['name'] as String,
    schedule: WorkSchedule.fromRow(r),
    office: lat == null || lng == null
        ? null
        : OfficeLocation(
            name: (r['office_name'] as String?) ?? '',
            latitude: lat.toDouble(),
            longitude: lng.toDouble(),
            radiusMeters:
                (r['office_radius_m'] as num?)?.toDouble() ??
                OfficeLocation.defaultRadius,
          ),
  );
}

Map<String, dynamic> officeToRow(OfficeLocation o) => {
  'office_name': o.name,
  'office_lat': o.latitude,
  'office_lng': o.longitude,
  'office_radius_m': o.radiusMeters,
};

AppUser userFromRow(Map<String, dynamic> r, {Company? company}) => AppUser(
  email: r['email'] as String,
  name: r['name'] as String,
  role: UserRole.values.byName(r['role'] as String),
  company: company ?? companyFromRow(r['companies'] as Map<String, dynamic>),
  employeeCode: r['employee_code'] as String?,
  department: (r['department'] as String?) ?? '',
  active: r['active'] == true,
  hasFace: r['face_embedding'] != null,
);

/// Pesan error dari Edge Function (`{"error": "..."}`), atau null.
String? functionError(FunctionException e) {
  final d = e.details;
  if (d is Map && d['error'] is String) return d['error'] as String;
  return null;
}

/// Error jaringan (offline, DNS, timeout) yang perlu pesan khusus.
bool isNetworkError(Object e) =>
    e is AuthRetryableFetchException || e is ClientException;

const networkMessage =
    'Tidak bisa terhubung ke server. Periksa koneksi internet lalu coba lagi.';
