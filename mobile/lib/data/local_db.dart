import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Database lokal sederhana untuk mode mock: tabel = list JSON di
/// SharedPreferences. Bentuk tabelnya sengaja mirip tabel server nanti:
///
///   companies : id, name, created_at
///   accounts  : email, password_hash, salt, name, role, company_id,
///               employee_code, department, active
///   events    : company_id, employee_code, type, timestamp, latitude,
///               longitude, distance_m, photo_path
///
/// Semua baris (kecuali companies) punya `company_id`, jadi data tiap
/// perusahaan terpisah.
class LocalDb {
  LocalDb._(this._prefs);
  final SharedPreferences _prefs;

  static Future<LocalDb>? _instance;
  static Future<LocalDb> open() =>
      _instance ??= SharedPreferences.getInstance().then(LocalDb._);

  /// Untuk test: lupakan instance lama setelah SharedPreferences di-reset.
  static void resetForTest() => _instance = null;

  List<Map<String, dynamic>> table(String name) {
    final raw = _prefs.getString('db.$name');
    if (raw == null) return [];
    return (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
  }

  Future<void> save(String name, List<Map<String, dynamic>> rows) =>
      _prefs.setString('db.$name', jsonEncode(rows));

  String? getValue(String key) => _prefs.getString('kv.$key');
  Future<void> setValue(String key, String? value) => value == null
      ? _prefs.remove('kv.$key')
      : _prefs.setString('kv.$key', value);
}

final _random = Random.secure();

// Bukan `1 << 32`: di web (JavaScript) geser bit dipotong ke 32-bit, hasilnya 0
// dan nextInt(0) melempar error.
String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
    '${_random.nextInt(1 << 30).toRadixString(36)}'
    '${_random.nextInt(1 << 30).toRadixString(36)}';

String newSalt() =>
    base64Encode(List.generate(16, (_) => _random.nextInt(256)));

String hashPassword(String password, String salt) =>
    sha256.convert(utf8.encode('$salt:$password')).toString();
