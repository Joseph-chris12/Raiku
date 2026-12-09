import 'package:flutter_test/flutter_test.dart';
import 'package:raiku_absen/data/local_db.dart';
import 'package:raiku_absen/features/auth/data/mock_auth_repository.dart';
import 'package:raiku_absen/features/company/data/company_repository.dart';
import 'package:raiku_absen/features/company/domain/office_location.dart';
import 'package:raiku_absen/services/maps_link/maps_link.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('parseMapsUrl', () {
    ParsedMapsLink p(String url) => parseMapsUrl(Uri.parse(url));

    test('prefers the pin (!3d!4d) over the viewport centre (@)', () {
      final r = p(
        'https://www.google.com/maps/place/Monumen+Nasional/'
        '@-6.1753924,106.8249641,17z/data=!3m1!4b1!4m6!3m5!1s0x2e69f5d2e764b12d:0x3d2ad6e1e0e9bcc8'
        '!8m2!3d-6.1753924!4d106.8271528!16zL20vMDNqMnI1',
      );
      expect(r.name, 'Monumen Nasional');
      expect(r.latitude, -6.1753924);
      expect(r.longitude, 106.8271528);
    });

    test('falls back to @lat,lng', () {
      final r = p('https://www.google.com/maps/@-7.2575,112.7521,15z');
      expect([r.latitude, r.longitude], [-7.2575, 112.7521]);
    });

    test('reads ?q= coordinates and names', () {
      expect(p('https://maps.google.com/?q=-6.2,106.81').latitude, -6.2);
      final named = p('https://maps.google.com/?q=Grand+Indonesia');
      expect(named.name, 'Grand Indonesia');
      expect(named.hasCoordinates, isFalse);
    });

    test('reads geo: URIs and rejects impossible values', () {
      expect(p('geo:-6.9,107.6').longitude, 107.6);
      expect(
        p('https://www.google.com/maps/@95.0,200.0,15z').hasCoordinates,
        isFalse,
      );
    });

    test('readMapsLink explains links without coordinates', () async {
      await expectLater(
        readMapsLink('https://maps.google.com/?q=Grand+Indonesia'),
        throwsA(isA<MapsLinkException>()),
      );
    });

    test('looksLikeMapsLink', () {
      expect(looksLikeMapsLink('https://maps.app.goo.gl/abc'), isTrue);
      expect(looksLikeMapsLink('halo'), isFalse);
    });
  });

  group('company office', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      LocalDb.resetForTest();
    });

    test('is unset for a new company, then saved per company', () async {
      final auth = MockAuthRepository();
      final maju = await auth.registerCompany(
        companyName: 'PT Maju',
        adminName: 'A',
        email: 'a@maju.test',
        password: 'rahasia123',
      );
      final jaya = await auth.registerCompany(
        companyName: 'CV Jaya',
        adminName: 'B',
        email: 'b@jaya.test',
        password: 'rahasia123',
      );
      expect(maju.company.office, isNull);

      await MockCompanyRepository().setOffice(
        maju.company.id,
        const OfficeLocation(
          name: 'Gedung A',
          latitude: -6.2,
          longitude: 106.8,
          radiusMeters: 120,
        ),
      );

      final again = await auth.signIn(
        email: 'a@maju.test',
        password: 'rahasia123',
      );
      expect(again.company.office?.name, 'Gedung A');
      expect(again.company.office?.radiusMeters, 120);

      final other = await auth.signIn(
        email: 'b@jaya.test',
        password: 'rahasia123',
      );
      expect(other.company.id, jaya.company.id);
      expect(
        other.company.office,
        isNull,
        reason: 'office belongs to one company only',
      );
    });

    test('isValidCoordinate rejects 0,0 and out-of-range values', () {
      expect(OfficeLocation.isValidCoordinate(-6.2, 106.8), isTrue);
      expect(OfficeLocation.isValidCoordinate(0, 0), isFalse);
      expect(OfficeLocation.isValidCoordinate(91, 0), isFalse);
    });
  });
}
