import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../domain/attendance_record.dart';
import 'attendance_repository.dart';

/// Klien untuk server Raiku (FastAPI di folder `raiku/web`).
///
/// Status: KERANGKA. [dailyReport] sudah cocok dengan `GET /api/attendance`.
/// [submit] butuh endpoint baru di server (mis. `POST /api/mobile/clock`) yang
/// menerima satu foto + lokasi — `/api/recognize` yang ada sekarang butuh
/// beberapa frame berturut-turut (voting), jadi satu selfie tidak akan tercatat.
class RaikuAttendanceRepository implements AttendanceRepository {
  RaikuAttendanceRepository(this.baseUrl, {http.Client? client})
    : _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;

  @override
  Future<ClockEvent> submit(ClockEvent event) async {
    final photo = event.photoPath == null
        ? null
        : base64Encode(await File(event.photoPath!).readAsBytes());
    final res = await _client.post(
      Uri.parse('$baseUrl/api/mobile/clock'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'company_id': event.companyId,
        'code': event.employeeCode,
        'type': event.type == ClockType.clockIn ? 'in' : 'out',
        'timestamp': event.timestamp.toIso8601String(),
        'latitude': event.latitude,
        'longitude': event.longitude,
        'image': photo,
      }),
    );
    if (res.statusCode >= 400) {
      throw AttendanceException(
        _detail(res) ?? 'Gagal mengirim absen (${res.statusCode}).',
      );
    }
    return event;
  }

  @override
  Future<List<ClockEvent>> eventsFor(
    String companyId,
    String employeeCode,
    DateTime day,
  ) async {
    // TODO: butuh endpoint riwayat per karyawan di server.
    return const [];
  }

  @override
  Future<List<AttendanceRow>> dailyReport(
    String companyId,
    DateTime day,
  ) async {
    // TODO: server Raiku masih satu perusahaan; perlu filter company_id di server.
    final date = day.toIso8601String().substring(0, 10);
    final res = await _client.get(
      Uri.parse('$baseUrl/api/attendance?date=$date'),
    );
    if (res.statusCode >= 400) {
      throw AttendanceException(
        _detail(res) ?? 'Gagal memuat rekap (${res.statusCode}).',
      );
    }
    final rows = (jsonDecode(res.body) as Map<String, dynamic>)['rows'] as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        AttendanceRow(
          employeeCode: r['code'] as String,
          name: r['name'] as String,
          department: (r['department'] as String?) ?? '',
          status: DayStatus.values.byName(r['status'] as String),
          clockIn: _time(day, r['clock_in'] as String?),
          clockOut: _time(day, r['clock_out'] as String?),
        ),
    ];
  }

  DateTime? _time(DateTime day, String? hms) {
    if (hms == null) return null;
    final p = hms.split(':').map(int.parse).toList();
    return DateTime(
      day.year,
      day.month,
      day.day,
      p[0],
      p[1],
      p.length > 2 ? p[2] : 0,
    );
  }

  String? _detail(http.Response res) {
    try {
      return (jsonDecode(res.body) as Map<String, dynamic>)['detail']
          ?.toString();
    } catch (_) {
      return null;
    }
  }
}
