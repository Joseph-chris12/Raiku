import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../company/domain/work_schedule.dart';
import '../domain/attendance_record.dart';

/// Slip yang muncul sebentar setelah absen tersimpan: jam dari server,
/// nama, jarak ke kantor, kemiripan wajah, dan kode slip. Tertutup sendiri
/// setelah [AttendanceSlipPage.autoClose] atau saat "Selesai" ditekan.
class AttendanceSlipPage extends StatefulWidget {
  const AttendanceSlipPage({
    super.key,
    required this.event,
    required this.name,
    required this.schedule,
  });

  final ClockEvent event;
  final String name;
  final WorkSchedule schedule;

  static const autoClose = Duration(seconds: 8);

  @override
  State<AttendanceSlipPage> createState() => _AttendanceSlipPageState();
}

class _AttendanceSlipPageState extends State<AttendanceSlipPage>
    with TickerProviderStateMixin {
  /// Slip "tercetak" naik dari bawah, lalu stempel jatuh.
  late final _print = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  )..forward();
  late final _stamp = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  late final _countdown = AnimationController(
    vsync: this,
    duration: AttendanceSlipPage.autoClose,
  );
  Timer? _stampDelay;

  @override
  void initState() {
    super.initState();
    _stampDelay = Timer(const Duration(milliseconds: 550), () {
      if (mounted) _stamp.forward();
    });
    _countdown
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) _close();
      })
      ..forward();
  }

  @override
  void dispose() {
    _stampDelay?.cancel();
    _print.dispose();
    _stamp.dispose();
    _countdown.dispose();
    super.dispose();
  }

  void _close() {
    if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final slide = CurvedAnimation(parent: _print, curve: Curves.easeOutCubic);
    return Scaffold(
      backgroundColor: Raiku.paper,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FadeTransition(
                    opacity: slide,
                    child: SlideTransition(
                      position: Tween(
                        begin: const Offset(0, 0.25),
                        end: Offset.zero,
                      ).animate(slide),
                      child: AttendanceSlip(
                        event: widget.event,
                        name: widget.name,
                        schedule: widget.schedule,
                        stamp: CurvedAnimation(
                          parent: _stamp,
                          curve: Curves.easeOutBack,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  AnimatedBuilder(
                    animation: _countdown,
                    builder: (_, _) => LinearProgressIndicator(
                      value: 1 - _countdown.value,
                      minHeight: 2,
                      color: Raiku.ink,
                      backgroundColor: Raiku.disabled,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _close, child: const Text('Selesai')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Isi slip (dipisah supaya bisa dites tanpa animasi).
class AttendanceSlip extends StatelessWidget {
  const AttendanceSlip({
    super.key,
    required this.event,
    required this.name,
    required this.schedule,
    this.stamp = kAlwaysCompleteAnimation,
  });

  final ClockEvent event;
  final String name;
  final WorkSchedule schedule;
  final Animation<double> stamp;

  @override
  Widget build(BuildContext context) {
    final at = schedule.officeTime(event.timestamp);
    final code = slipCode(event, at);
    final zone = schedule.zone.label;
    final type = switch (event.type) {
      ClockType.clockIn when schedule.isLate(event.timestamp) =>
        'MASUK · TELAT',
      ClockType.clockIn => 'MASUK',
      ClockType.clockOut => 'PULANG',
    };
    final score = event.faceScore;

    return Container(
      decoration: Raiku.box(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Lubang kertas.
          Container(
            color: const Color(0xFFFAFAF8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < 8; i++)
                  Container(
                    width: 13,
                    height: 13,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Raiku.ink, width: 1.5),
                    ),
                  ),
              ],
            ),
          ),
          const _Rule(dash: 4, gap: 3, thickness: 1.2),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('RAIKU // SLIP ABSENSI', style: _label),
                    ),
                    Text(
                      DateFormat('dd MMM yyyy', 'id').format(at).toUpperCase(),
                      style: _label,
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                ScaleTransition(
                  scale: Tween(begin: 1.6, end: 1.0).animate(stamp),
                  child: FadeTransition(
                    opacity: stamp,
                    child: _Stamp(
                      'TERCATAT · ${DateFormat('HH:mm:ss').format(at)}',
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1.2, color: Raiku.ink),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 10),
            child: Column(
              children: [
                _Row('NAMA', shortName(name)),
                const _Rule(dash: 1.5, gap: 1.5, thickness: 1.2),
                _Row('ABSEN', '$type ($zone)'),
                const _Rule(dash: 1.5, gap: 1.5, thickness: 1.2),
                _Row('LOKASI', '${event.distanceMeters.round()} M DARI KANTOR'),
                const _Rule(dash: 1.5, gap: 1.5, thickness: 1.2),
                _Row(
                  'FACE MATCH',
                  score == null ? '-' : '${(score * 100).toStringAsFixed(1)}%',
                ),
                const _Rule(dash: 1.5, gap: 1.5, thickness: 1.2),
                _Row('HASH', '#${code.split('-').take(2).join('-')}'),
              ],
            ),
          ),
          const _Rule(dash: 4, gap: 3, thickness: 1.2),
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 22, 40, 20),
            child: Column(
              children: [
                SizedBox(
                  height: 54,
                  width: double.infinity,
                  child: CustomPaint(painter: _BarsPainter(code)),
                ),
                const SizedBox(height: 10),
                Text(code, style: _label.copyWith(letterSpacing: 2)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static final _label = Raiku.label(
    color: Raiku.muted,
    size: 12,
    weight: FontWeight.w500,
  ).copyWith(letterSpacing: 1.5);
}

/// "Takka Wijaya" → "TAKKA W."; satu kata dibiarkan.
String shortName(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.length < 2) return name.trim().toUpperCase();
  return '${parts.first} ${parts.last[0]}.'.toUpperCase();
}

/// Kode slip "RK-8829A-20261208": 5 heks dari id absen + perusahaan +
/// karyawan + jam (FNV-1a), lalu tanggal kantor. Untuk rujukan saja,
/// bukan tanda tangan kriptografis.
String slipCode(ClockEvent e, DateTime officeTime) {
  var h = 0x811c9dc5;
  final src =
      '${e.id}|${e.companyId}|${e.employeeCode}|'
      '${e.timestamp.toUtc().millisecondsSinceEpoch}';
  for (final c in src.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  final hex = (h & 0xfffff).toRadixString(16).toUpperCase().padLeft(5, '0');
  return 'RK-$hex-${DateFormat('yyyyMMdd').format(officeTime)}';
}

class _Stamp extends StatelessWidget {
  const _Stamp(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -2.2 * math.pi / 180,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        decoration: BoxDecoration(
          border: Border.all(color: Raiku.ok, width: 2.5),
          borderRadius: const BorderRadius.all(Radius.circular(6)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            style: const TextStyle(
              fontFamily: Raiku.mono,
              fontWeight: FontWeight.w600,
              fontSize: 24,
              color: Raiku.ok,
              letterSpacing: 1,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Text(label, style: AttendanceSlip._label),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontFamily: Raiku.mono,
                fontWeight: FontWeight.w500,
                fontSize: 16,
                color: Raiku.ink,
                letterSpacing: 1,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Garis putus-putus / titik-titik selebar slip.
class _Rule extends StatelessWidget {
  const _Rule({required this.dash, required this.gap, required this.thickness});
  final double dash;
  final double gap;
  final double thickness;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: thickness,
    width: double.infinity,
    child: CustomPaint(painter: _DashPainter(dash, gap)),
  );
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.dash, this.gap);
  final double dash;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Raiku.ink;
    for (double x = 0; x < size.width; x += dash + gap) {
      canvas.drawRect(
        Rect.fromLTWH(x, 0, math.min(dash, size.width - x), size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.dash != dash || old.gap != gap;
}

/// Hiasan bergaya barcode dari kode slip (tidak untuk dipindai).
class _BarsPainter extends CustomPainter {
  _BarsPainter(this.code);
  final String code;

  @override
  void paint(Canvas canvas, Size size) {
    // Tiap karakter (tanpa "RK" dan "-") → 2 batang + 2 spasi, 1–3 unit.
    final units = <int>[];
    for (final c in code.substring(3).replaceAll('-', '').codeUnits) {
      for (var i = 0; i < 4; i++) {
        units.add(1 + ((c * 7 + i * 13 + (c >> i)) % 3));
      }
    }
    final total = units.fold<int>(0, (a, b) => a + b);
    final unit = size.width / total;
    final paint = Paint()..color = Raiku.ink;
    var x = 0.0;
    for (var i = 0; i < units.length; i++) {
      final w = units[i] * unit;
      if (i.isEven) canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), paint);
      x += w;
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.code != code;
}
