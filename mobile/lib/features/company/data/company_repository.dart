import '../../../data/local_db.dart';
import '../domain/office_location.dart';
import '../domain/work_schedule.dart';

/// Pengaturan tingkat perusahaan yang diubah admin.
abstract interface class CompanyRepository {
  Future<void> setOffice(String companyId, OfficeLocation office);

  /// Jam absen dan zona waktu kantor.
  Future<void> setSchedule(String companyId, WorkSchedule schedule);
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

  @override
  Future<void> setSchedule(String companyId, WorkSchedule schedule) async {
    final db = await LocalDb.open();
    final companies = db.table('companies');
    companies.firstWhere((c) => c['id'] == companyId)['schedule'] = schedule
        .toRow();
    await db.save('companies', companies);
  }
}
