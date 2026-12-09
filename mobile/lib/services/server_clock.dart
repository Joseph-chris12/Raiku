import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../core/config/app_config.dart';

/// Jam server. Jam HP bisa salah atau sengaja diubah, jadi yang ditampilkan
/// dan dipakai untuk mengecek jam absen adalah jam server: aplikasi mengukur
/// selisih jam HP dengan jam database sekali, lalu menambahkannya.
/// Waktu absen yang tersimpan tetap diisi database (`now()`).
class ServerClock {
  ServerClock(this._fetch);

  /// Ambil jam server; null = mode mock (pakai jam HP).
  final Future<DateTime> Function()? _fetch;

  Duration _offset = Duration.zero;
  DateTime? _syncedAt;

  /// Sudah tersinkron dengan server (selalu true di mode mock).
  bool get synced => _fetch == null || _syncedAt != null;

  DateTime now() => DateTime.now().add(_offset);

  /// Sinkronkan (paling sering sekali per menit kecuali [force]).
  Future<void> sync({bool force = false}) async {
    final fetch = _fetch;
    if (fetch == null) return;
    final last = _syncedAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last).inMinutes < 1) {
      return;
    }
    final sent = DateTime.now();
    final server = await fetch();
    final received = DateTime.now();
    // Anggap jam server dibaca di tengah perjalanan request.
    final mid = sent.add(received.difference(sent) ~/ 2);
    _offset = server.difference(mid);
    _syncedAt = received;
  }
}

final serverClockProvider = Provider<ServerClock>((ref) {
  if (AppConfig.useMock) return ServerClock(null);
  final db = sb.Supabase.instance.client;
  return ServerClock(() async {
    final v = await db.rpc('server_time');
    return DateTime.parse(v as String);
  });
});
