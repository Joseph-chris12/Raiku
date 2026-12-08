import '../../../data/local_db.dart';
import '../domain/office_location.dart';

/// Pengaturan tingkat perusahaan yang diubah admin.
abstract interface class CompanyRepository {
  Future<void> setOffice(String companyId, OfficeLocation office);
}

class MockCompanyRepository implements CompanyRepository {
  @override
  Future<void> setOffice(String companyId, OfficeLocation office) async {
    final db = await LocalDb.open();
    final companies = db.table('companies');
    final row = companies.firstWhere((c) => c['id'] == companyId);
    row['office'] = office.toRow();
    await db.save('companies', companies);
  }
}
