import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../data/supabase/supabase_rows.dart';
import '../../auth/data/account_rows.dart' show normalizeEmail;
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/app_user.dart';
import '../domain/office_location.dart';
import '../domain/work_schedule.dart';
import 'company_repository.dart';
import 'member_repository.dart';

class SupabaseCompanyRepository implements CompanyRepository {
  SupabaseCompanyRepository(this._db);
  final sb.SupabaseClient _db;

  @override
  Future<void> setOffice(String companyId, OfficeLocation office) async {
    final updated = await _db
        .from('companies')
        .update(officeToRow(office))
        .eq('id', companyId)
        .select('id');
    // RLS menyaring diam-diam: 0 baris = bukan admin perusahaan ini.
    if (updated.isEmpty) {
      throw const AuthException(
        'Hanya admin yang bisa mengubah lokasi kantor.',
      );
    }
  }

  @override
  Future<void> setSchedule(String companyId, WorkSchedule schedule) async {
    try {
      final updated = await _db
          .from('companies')
          .update(schedule.toRow())
          .eq('id', companyId)
          .select('id');
      if (updated.isEmpty) {
        throw const AuthException('Hanya admin yang bisa mengubah jam kerja.');
      }
    } on sb.PostgrestException catch (e) {
      throw AuthException(
        e.code == '23514'
            ? 'Urutan jam tidak valid: masuk dibuka ≤ batas telat < pulang.'
            : 'Gagal menyimpan jam kerja: ${e.message}',
      );
    } catch (e) {
      if (isNetworkError(e)) throw const AuthException(networkMessage);
      rethrow;
    }
  }
}

/// Karyawan perusahaan. Akun baru dibuat oleh Edge Function `create-member`
/// karena membuat akun untuk orang lain butuh kunci server.
class SupabaseMemberRepository implements MemberRepository {
  SupabaseMemberRepository(this._db);
  final sb.SupabaseClient _db;

  @override
  Future<List<AppUser>> members(String companyId) async {
    final rows = await _db
        .from('profiles')
        .select(profileWithCompany)
        .eq('company_id', companyId)
        .eq('role', UserRole.user.name)
        .order('employee_code');
    return rows.map(userFromRow).toList();
  }

  @override
  Future<AppUser> addMember({
    required String companyId,
    required String name,
    required String email,
    required String password,
    required List<double> faceEmbedding,
    String department = '',
  }) async {
    final Map<String, dynamic> profile;
    try {
      final res = await _db.functions.invoke(
        'create-member',
        body: {
          'name': name.trim(),
          'email': normalizeEmail(email),
          'password': password,
          'department': department.trim(),
          'face_embedding': faceEmbedding,
        },
      );
      profile = (res.data as Map)['profile'] as Map<String, dynamic>;
    } on sb.FunctionException catch (e) {
      throw AuthException(
        functionError(e) ?? 'Gagal menambah karyawan (${e.status}).',
      );
    } catch (e) {
      if (isNetworkError(e)) throw const AuthException(networkMessage);
      rethrow;
    }
    final row = await _db
        .from('profiles')
        .select(profileWithCompany)
        .eq('user_id', profile['user_id'] as String)
        .single();
    return userFromRow(row);
  }

  /// Hanya embedding yang disimpan (RLS: hanya admin perusahaan itu).
  /// Database mencatat waktunya di `face_updated_at`.
  @override
  Future<void> setFace(AppUser member, List<double> faceEmbedding) async {
    try {
      final updated = await _db
          .from('profiles')
          .update({'face_embedding': faceEmbedding})
          .eq('email', normalizeEmail(member.email))
          .select('user_id');
      if (updated.isEmpty) {
        throw const AuthException(
          'Hanya admin yang bisa mendaftarkan wajah karyawan.',
        );
      }
    } on sb.PostgrestException catch (e) {
      throw AuthException('Gagal menyimpan wajah: ${e.message}');
    } catch (e) {
      if (isNetworkError(e)) throw const AuthException(networkMessage);
      rethrow;
    }
  }

  @override
  Future<void> setActive(String companyId, String email, bool active) async {
    final updated = await _db
        .from('profiles')
        .update({'active': active})
        .eq('company_id', companyId)
        .eq('email', normalizeEmail(email))
        .select('user_id');
    if (updated.isEmpty) {
      throw const AuthException(
        'Akun tidak ditemukan atau tidak boleh diubah.',
      );
    }
  }
}
