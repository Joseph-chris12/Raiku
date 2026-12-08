import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../core/config/app_config.dart';
import '../features/company/domain/office_location.dart';

class LocationException implements Exception {
  const LocationException(this.message, {this.openSettings = false});
  final String message;

  /// true bila pengguna harus membuka Pengaturan untuk memberi izin.
  final bool openSettings;
  @override
  String toString() => message;
}

class GeofenceResult {
  const GeofenceResult(this.position, this.distanceMeters, this.office);
  final Position position;
  final double distanceMeters;
  final OfficeLocation office;
  bool get inside => distanceMeters <= office.radiusMeters;
}

final locationServiceProvider = Provider((ref) => LocationService());

class LocationService {
  /// Minta izin lokasi bila perlu, lalu ambil posisi saat ini.
  Future<Position> currentPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationException(
        'GPS mati. Nyalakan layanan lokasi lalu coba lagi.',
        openSettings: true,
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const LocationException(
        'Izin lokasi ditolak. Absen membutuhkan lokasi kamu.',
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationException(
        'Izin lokasi diblokir. Buka Pengaturan dan izinkan akses lokasi.',
        openSettings: true,
      );
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
    if (AppConfig.rejectMockedLocation && position.isMocked) {
      throw const LocationException(
        'Lokasi palsu terdeteksi. Matikan aplikasi fake GPS.',
      );
    }
    return position;
  }

  /// Posisi saat ini beserta jaraknya ke kantor perusahaan.
  Future<GeofenceResult> checkOffice(OfficeLocation office) async {
    final p = await currentPosition();
    final distance = Geolocator.distanceBetween(
      p.latitude,
      p.longitude,
      office.latitude,
      office.longitude,
    );
    return GeofenceResult(p, distance, office);
  }

  Future<void> openSettings() => Geolocator.openAppSettings();
}
