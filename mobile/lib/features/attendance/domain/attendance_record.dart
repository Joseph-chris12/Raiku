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
}
