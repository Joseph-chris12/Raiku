import 'package:flutter/foundation.dart';

/// Konfigurasi aplikasi. Nilai bisa di-override saat build, mis.:
///   flutter run --dart-define=USE_MOCK=true
class AppConfig {
  const AppConfig._();

  /// true = data disimpan di HP saja (tanpa backend), untuk uji coba offline.
  /// false (default) = Supabase.
  static const bool useMock = bool.fromEnvironment('USE_MOCK');

  /// Proyek Supabase `raiku-absen`. Kunci publishable memang untuk aplikasi
  /// klien (aman disebar); keamanan data dijaga oleh RLS di database.
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://efydaetaeyaeabvpboqu.supabase.co',
  );
  static const String supabaseKey = String.fromEnvironment(
    'SUPABASE_KEY',
    defaultValue: 'sb_publishable_GhS9kTTcU5uQ6v6PONtzMg_Xb9NvxXq',
  );

  /// Tolak lokasi palsu (aplikasi fake GPS, atau lokasi simulasi di simulator).
  /// Default hanya di build release supaya tetap bisa diuji di simulator.
  static const bool rejectMockedLocation = bool.fromEnvironment(
    'REJECT_FAKE_GPS',
    defaultValue: kReleaseMode,
  );

  /// Batas kemiripan wajah (kosinus ArcFace, 0..1) agar selfie dianggap
  /// orang yang sama dengan foto terdaftar. Orang berbeda biasanya < 0,25,
  /// orang yang sama biasanya > 0,5.
  static final double faceMatchThreshold =
      double.tryParse(const String.fromEnvironment('FACE_MATCH_THRESHOLD')) ??
      0.40;
}
