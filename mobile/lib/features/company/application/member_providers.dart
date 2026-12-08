import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/app_user.dart';
import '../data/company_repository.dart';
import '../data/member_repository.dart';

final companyRepositoryProvider = Provider<CompanyRepository>((ref) {
  // TODO: implementasi server saat USE_MOCK=false.
  return MockCompanyRepository();
});

final memberRepositoryProvider = Provider<MemberRepository>((ref) {
  // TODO: implementasi server saat USE_MOCK=false.
  return MockMemberRepository();
});

/// Karyawan di perusahaan admin yang sedang login.
final membersProvider = FutureProvider.autoDispose<List<AppUser>>((ref) {
  final companyId = ref.watch(authControllerProvider).user?.company.id;
  if (companyId == null) return const [];
  return ref.watch(memberRepositoryProvider).members(companyId);
});
