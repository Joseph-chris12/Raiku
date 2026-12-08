/// Titik kantor dan radius geofence milik satu perusahaan. Diatur admin di
/// halaman Pengaturan; karyawan hanya bisa absen di dalam radius ini.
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

  static const minRadius = 30.0;
  static const maxRadius = 1000.0;
  static const defaultRadius = 150.0;

  /// Lintang/bujur masuk akal (bukan 0,0 dan di dalam rentang bumi).
  static bool isValidCoordinate(double lat, double lng) =>
      lat >= -90 &&
      lat <= 90 &&
      lng >= -180 &&
      lng <= 180 &&
      !(lat == 0 && lng == 0);

  Map<String, dynamic> toRow() => {
    'name': name,
    'lat': latitude,
    'lng': longitude,
    'radius_m': radiusMeters,
  };

  static OfficeLocation? fromRow(Object? row) {
    if (row is! Map) return null;
    return OfficeLocation(
      name: row['name'] as String? ?? 'Kantor',
      latitude: (row['lat'] as num).toDouble(),
      longitude: (row['lng'] as num).toDouble(),
      radiusMeters: (row['radius_m'] as num).toDouble(),
    );
  }
}
