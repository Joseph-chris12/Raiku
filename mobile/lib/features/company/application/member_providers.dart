import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../../core/config/app_config.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/app_user.dart';
import '../data/company_repository.dart';
import '../data/member_repository.dart';
import '../data/supabase_company_repositories.dart';

final companyRepositoryProvider = Provider<CompanyRepository>(
  (ref) => AppConfig.useMock
      ? MockCompanyRepository()
      : SupabaseCompanyRepository(Supabase.instance.client),
);

final memberRepositoryProvider = Provider<MemberRepository>(
  (ref) => AppConfig.useMock
      ? MockMemberRepository()
      : SupabaseMemberRepository(Supabase.instance.client),
);

/// Karyawan di perusahaan admin yang sedang login.
final membersProvider = FutureProvider.autoDispose<List<AppUser>>((ref) {
  final companyId = ref.watch(authControllerProvider).user?.company.id;
  if (companyId == null) return const [];
  return ref.watch(memberRepositoryProvider).members(companyId);
});
