/// Konfigurasi aplikasi. Nilai bisa di-override saat build:
///   flutter run --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=http://10.0.0.5:8000
class AppConfig {
  const AppConfig._();

  /// true = pakai data dummy di memori (tanpa backend). Default untuk tahap kerangka.
  static const bool useMock = bool.fromEnvironment(
    'USE_MOCK',
    defaultValue: true,
  );

  /// Alamat server Raiku (FastAPI). Dipakai saat [useMock] = false.
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:8000',
  );

  /// Titik kantor dan radius geofence. GANTI dengan koordinat kantor sebenarnya.
  static const OfficeLocation office = OfficeLocation(
    name: 'Kantor Pusat',
    latitude: -6.175392,
    longitude: 106.827153,
    radiusMeters: 150,
  );

  /// Tolak lokasi palsu (aplikasi fake GPS, atau lokasi simulasi di simulator).
  /// Di mode mock dimatikan supaya bisa diuji di simulator.
  static const bool rejectMockedLocation = bool.fromEnvironment(
    'REJECT_FAKE_GPS',
    defaultValue: !useMock,
  );
}

class OfficeLocation {
  const OfficeLocation({
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.radiusMeters,
  });

  final String name;
  final double latitude;
  final double longitude;
  final double radiusMeters;
}
