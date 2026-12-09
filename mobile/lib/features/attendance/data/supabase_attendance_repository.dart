import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../data/supabase/supabase_rows.dart';
import '../../../services/face/face_policy.dart';
import '../../auth/domain/app_user.dart';
import '../../company/domain/work_schedule.dart';
import '../domain/attendance_record.dart';
import 'attendance_repository.dart';

/// Absensi di tabel `attendance_events`; selfie di bucket Storage `selfies`
/// (privat, path `<company_id>/<user_id>/<waktu>.jpg`). Waktu absen, kode
/// karyawan, dan perusahaan diisi oleh database, bukan dari HP.
class SupabaseAttendanceRepository implements AttendanceRepository {
  SupabaseAttendanceRepository(this._db);
  final sb.SupabaseClient _db;

  /// Kolom absen tanpa embedding wajah (besar dan tidak perlu di rekap).
  static const _columns =
      'id, company_id, employee_code, type, ts, latitude, longitude, '
      'distance_m, photo_path, face_score';

  static ClockEvent _fromRow(Map<String, dynamic> r) => ClockEvent(
    companyId: r['company_id'] as String,
    employeeCode: r['employee_code'] as String,
    type: ClockType.values.byName(r['type'] as String),
    timestamp: DateTime.parse(r['ts'] as String).toLocal(),
    latitude: (r['latitude'] as num).toDouble(),
    longitude: (r['longitude'] as num).toDouble(),
    distanceMeters: (r['distance_m'] as num).toDouble(),
    photoPath: r['photo_path'] as String?,
    id: (r['id'] as num?)?.toInt(),
    faceScore: (r['face_score'] as num?)?.toDouble(),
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
    List<double>? faceEmbedding,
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
            'face_embedding': faceEmbedding,
          })
          .select(_columns)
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
  Future<FaceReference?> myFaceReference() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return null;
    try {
      final profile = await _db
          .from('profiles')
          .select('face_embedding, face_updated_at')
          .eq('user_id', uid)
          .maybeSingle();
      final anchor = embeddingFromJson(profile?['face_embedding']);
      if (anchor == null) return null;
      final since = DateTime.now().toUtc().subtract(FacePolicy.window);
      final rows = await _db
          .from('attendance_events')
          .select('face_embedding, face_score, ts')
          .eq('user_id', uid)
          .not('face_embedding', 'is', null)
          .gte('ts', since.toIso8601String())
          .order('ts', ascending: false)
          .limit(100);
      return FaceReference(
        anchor: anchor,
        since:
            DateTime.tryParse(profile!['face_updated_at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        recent: [
          for (final r in rows)
            if (embeddingFromJson(r['face_embedding']) case final e?)
              FaceSample(
                e,
                DateTime.parse(r['ts'] as String),
                score: (r['face_score'] as num?)?.toDouble(),
              ),
        ],
      );
    } on sb.PostgrestException catch (e) {
      throw AttendanceException('Gagal mengambil data wajah: ${e.message}');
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
        .select(_columns)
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
    DateTime day, {
    WorkSchedule schedule = const WorkSchedule(),
  }) async {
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
          schedule: schedule,
          events: events
              .where((e) => e.employeeCode == s['employee_code'])
              .toList(),
        ),
    ];
  }
}
