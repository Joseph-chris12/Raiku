import '../../company/domain/work_schedule.dart';

enum ClockType { clockIn, clockOut }

/// Status harian, mengikuti aturan Raiku (present / late / absent / incomplete).
enum DayStatus { present, late, absent, incomplete }

extension DayStatusLabel on DayStatus {
  String get label => switch (this) {
    DayStatus.present => 'Hadir',
    DayStatus.late => 'Telat',
    DayStatus.absent => 'Alpa',
    DayStatus.incomplete => 'Belum lengkap',
  };
}

/// Satu kali absen dari HP: siapa, kapan, di mana, dan foto selfie-nya.
class ClockEvent {
  const ClockEvent({
    required this.companyId,
    required this.employeeCode,
    required this.type,
    required this.timestamp,
    required this.latitude,
    required this.longitude,
    required this.distanceMeters,
    this.photoPath,
    this.id,
    this.faceScore,
  });

  final String companyId;
  final String employeeCode;
  final ClockType type;
  final DateTime timestamp;
  final double latitude;
  final double longitude;

  /// Jarak ke titik kantor saat absen.
  final double distanceMeters;
  final String? photoPath;

  /// Nomor absen di database (diisi setelah tersimpan).
  final int? id;

  /// Kemiripan wajah 0..1 yang dihitung server (diisi setelah tersimpan).
  final double? faceScore;

  Map<String, dynamic> toRow() => {
    'company_id': companyId,
    'employee_code': employeeCode,
    'type': type.name,
    'timestamp': timestamp.toIso8601String(),
    'latitude': latitude,
    'longitude': longitude,
    'distance_m': distanceMeters,
    'photo_path': photoPath,
  };

  factory ClockEvent.fromRow(Map<String, dynamic> r) => ClockEvent(
    companyId: r['company_id'] as String,
    employeeCode: r['employee_code'] as String,
    type: ClockType.values.byName(r['type'] as String),
    timestamp: DateTime.parse(r['timestamp'] as String),
    latitude: (r['latitude'] as num).toDouble(),
    longitude: (r['longitude'] as num).toDouble(),
    distanceMeters: (r['distance_m'] as num).toDouble(),
    photoPath: r['photo_path'] as String?,
    id: (r['id'] as num?)?.toInt(),
    faceScore: (r['face_score'] as num?)?.toDouble(),
  );
}

/// Ringkasan kehadiran satu karyawan pada satu hari (untuk halaman admin).
class AttendanceRow {
  const AttendanceRow({
    required this.employeeCode,
    required this.name,
    required this.department,
    required this.status,
    this.clockIn,
    this.clockOut,
  });

  final String employeeCode;
  final String name;
  final String department;
  final DayStatus status;
  final DateTime? clockIn;
  final DateTime? clockOut;

  /// Ringkas absen satu karyawan pada [day]: masuk pertama, pulang terakhir.
  factory AttendanceRow.summarize({
    required String employeeCode,
    required String name,
    required String department,
    required DateTime day,
    required List<ClockEvent> events,
    WorkSchedule schedule = const WorkSchedule(),
  }) {
    final ins = events.where((e) => e.type == ClockType.clockIn);
    final outs = events.where((e) => e.type == ClockType.clockOut);
    final clockIn = ins.isEmpty ? null : ins.first.timestamp;
    final clockOut = outs.isEmpty ? null : outs.last.timestamp;

    final DayStatus status;
    if (clockIn == null) {
      status = DayStatus.absent;
    } else if (clockOut == null) {
      status = DayStatus.incomplete;
    } else {
      // Batas telat diatur admin, dibandingkan dalam waktu kantor.
      status = schedule.isLate(clockIn) ? DayStatus.late : DayStatus.present;
    }
    return AttendanceRow(
      employeeCode: employeeCode,
      name: name,
      department: department,
      status: status,
      clockIn: clockIn,
      clockOut: clockOut,
    );
  }
}
