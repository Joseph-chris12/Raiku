import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../data/supabase/supabase_rows.dart';
import '../../auth/domain/app_user.dart';
import '../domain/attendance_record.dart';
import 'attendance_repository.dart';

/// Absensi di tabel `attendance_events`; selfie di bucket Storage `selfies`
/// (privat, path `<company_id>/<user_id>/<waktu>.jpg`). Waktu absen, kode
/// karyawan, dan perusahaan diisi oleh database, bukan dari HP.
class SupabaseAttendanceRepository implements AttendanceRepository {
  SupabaseAttendanceRepository(this._db);
  final sb.SupabaseClient _db;

  static ClockEvent _fromRow(Map<String, dynamic> r) => ClockEvent(
    companyId: r['company_id'] as String,
    employeeCode: r['employee_code'] as String,
    type: ClockType.values.byName(r['type'] as String),
    timestamp: DateTime.parse(r['ts'] as String).toLocal(),
    latitude: (r['latitude'] as num).toDouble(),
    longitude: (r['longitude'] as num).toDouble(),
    distanceMeters: (r['distance_m'] as num).toDouble(),
    photoPath: r['photo_path'] as String?,
  );

  /// Rentang satu hari lokal, dalam UTC untuk query.
  static (String, String) _dayRange(DateTime day) {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    return (start.toUtc().toIso8601String(), end.toUtc().toIso8601String());
  }

  @override
  Future<ClockEvent> submit(
    ClockEvent event, {
    Uint8List? photo,
    double? faceScore,
  }) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) {
      throw const AttendanceException('Sesi habis. Silakan masuk lagi.');
    }
    try {
      String? photoPath;
      if (photo != null) {
        photoPath =
            '${event.companyId}/$uid/'
            '${DateTime.now().toUtc().millisecondsSinceEpoch}.jpg';
        await _db.storage
            .from('selfies')
            .uploadBinary(
              photoPath,
              photo,
              fileOptions: const sb.FileOptions(contentType: 'image/jpeg'),
            );
      }
      final row = await _db
          .from('attendance_events')
          .insert({
            'user_id': uid,
            'type': event.type.name,
            'latitude': event.latitude,
            'longitude': event.longitude,
            'distance_m': event.distanceMeters,
            'photo_path': photoPath,
            'face_score': faceScore,
          })
          .select()
          .single();
      return _fromRow(row);
    } on sb.StorageException catch (e) {
      throw AttendanceException('Gagal mengunggah foto: ${e.message}');
    } on sb.PostgrestException catch (e) {
      throw AttendanceException(e.message);
    } catch (e) {
      if (isNetworkError(e)) throw const AttendanceException(networkMessage);
      rethrow;
    }
  }

  @override
  Future<Uint8List?> myFacePhoto() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return null;
    try {
      final row = await _db
          .from('profiles')
          .select('face_path')
          .eq('user_id', uid)
          .maybeSingle();
      final path = row?['face_path'] as String?;
      if (path == null) return null;
      return await _db.storage.from('faces').download(path);
    } on sb.StorageException catch (e) {
      throw AttendanceException('Gagal mengambil foto wajah: ${e.message}');
    } catch (e) {
      if (isNetworkError(e)) throw const AttendanceException(networkMessage);
      rethrow;
    }
  }

  Future<List<ClockEvent>> _events(
    String companyId,
    DateTime day, {
    String? employeeCode,
  }) async {
    final (from, to) = _dayRange(day);
    var q = _db
        .from('attendance_events')
        .select()
        .eq('company_id', companyId)
        .gte('ts', from)
        .lt('ts', to);
    if (employeeCode != null) q = q.eq('employee_code', employeeCode);
    final rows = await q.order('ts');
    return rows.map(_fromRow).toList();
  }

  @override
  Future<List<ClockEvent>> eventsFor(
    String companyId,
    String employeeCode,
    DateTime day,
  ) => _events(companyId, day, employeeCode: employeeCode);

  @override
  Future<List<AttendanceRow>> dailyReport(
    String companyId,
    DateTime day,
  ) async {
    final staff = await _db
        .from('profiles')
        .select('employee_code, name, department')
        .eq('company_id', companyId)
        .eq('role', UserRole.user.name)
        .eq('active', true)
        .order('employee_code');
    final events = await _events(companyId, day);
    return [
      for (final s in staff)
        AttendanceRow.summarize(
          employeeCode: s['employee_code'] as String,
          name: s['name'] as String,
          department: (s['department'] as String?) ?? '',
          day: day,
          events: events
              .where((e) => e.employeeCode == s['employee_code'])
              .toList(),
        ),
    ];
  }
}
