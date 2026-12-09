import 'package:flutter/foundation.dart';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/raiku_widgets.dart';
import '../../../core/widgets/server_time_text.dart';
import '../../../services/server_clock.dart';
import '../../../services/face/face_engine.dart';
import '../../../services/face/face_policy.dart';
import '../../../services/location_service.dart';
import '../../auth/application/auth_controller.dart';
import '../application/attendance_providers.dart';
import '../data/attendance_repository.dart';
import '../domain/attendance_record.dart';
import 'attendance_slip_page.dart';

/// Alur absen: 1) cek lokasi di dalam geofence kantor, 2) selfie dicocokkan
/// dengan wajah terdaftar dan absen terbaru (supaya tidak bisa titip absen),
/// dan tidak boleh sama dengan selfie absen sebelumnya, 3) kirim. Server
/// memeriksa ulang langkah 2.
class ClockCapturePage extends ConsumerStatefulWidget {
  const ClockCapturePage({super.key, required this.type});
  final ClockType type;

  @override
  ConsumerState<ClockCapturePage> createState() => _ClockCapturePageState();
}

enum _Step { locating, outside, camera, verifying, submitting }

class _ClockCapturePageState extends ConsumerState<ClockCapturePage> {
  _Step _step = _Step.locating;
  GeofenceResult? _geo;
  String? _error;
  bool _errorNeedsSettings = false;

  CameraController? _camera;
  bool _noCamera = false;

  /// Data pembanding wajah, diambil sekali per halaman.
  FaceReference? _reference;

  @override
  void initState() {
    super.initState();
    // Muat model wajah sambil menunggu GPS.
    ref.read(faceEngineProvider).warmUp().ignore();
    _checkLocation();
  }

  @override
  void dispose() {
    _camera?.dispose();
    super.dispose();
  }

  /// Matikan kamera (mis. saat slip tampil); preview tidak tampil lagi.
  void _stopCamera() {
    final c = _camera;
    _camera = null;
    c?.dispose();
  }

  Future<void> _checkLocation() async {
    setState(() {
      _step = _Step.locating;
      _error = null;
    });
    try {
      // Ambil ulang data perusahaan: admin mungkin baru mengubah lokasi kantor.
      await ref.read(authControllerProvider.notifier).reload();
      final company = ref.read(authControllerProvider).user!.company;
      final office = company.office;
      if (!mounted) return;
      final blocked = await _scheduleBlock();
      if (!mounted) return;
      if (blocked != null) {
        setState(() {
          _error = blocked;
          _errorNeedsSettings = false;
        });
        return;
      }
      if (office == null) {
        setState(() {
          _error =
              'Lokasi kantor belum diatur oleh admin perusahaan. Hubungi '
              'admin untuk mengaturnya di menu Pengaturan.';
          _errorNeedsSettings = false;
        });
        return;
      }
      final geo = await ref.read(locationServiceProvider).checkOffice(office);
      if (!mounted) return;
      _geo = geo;
      if (geo.inside) {
        setState(() => _step = _Step.camera);
        await _startCamera();
      } else {
        setState(() => _step = _Step.outside);
      }
    } on LocationException catch (e) {
      setState(() {
        _error = e.message;
        _errorNeedsSettings = e.openSettings;
      });
    } catch (e) {
      setState(() => _error = 'Gagal mengambil lokasi: $e');
    }
  }

  Future<void> _startCamera() async {
    // "Coba lagi" setelah gagal: pakai kamera yang sudah terbuka.
    if (_camera != null || _noCamera) return;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _noCamera = true);
        return;
      }
      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await controller.initialize(); // memicu dialog izin kamera
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _camera = controller);
    } on CameraException catch (e) {
      setState(() {
        _error = switch (e.code) {
          'CameraAccessDenied' ||
          'CameraAccessDeniedWithoutPrompt' ||
          'CameraAccessRestricted' =>
            'Izin kamera ditolak. Buka Pengaturan dan izinkan akses kamera.',
          _ => 'Kamera gagal dibuka: ${e.description}',
        };
        _errorNeedsSettings = e.code.startsWith('CameraAccess');
      });
    }
  }

  /// Pesan bila sekarang (jam server) belum boleh absen, atau null.
  Future<String?> _scheduleBlock() async {
    final clock = ref.read(serverClockProvider);
    try {
      await clock.sync();
    } catch (_) {
      // Tidak bisa cek jam server: biarkan server yang menolak saat kirim.
      return null;
    }
    final company = ref.read(authControllerProvider).user!.company;
    return company.schedule.blockReason(widget.type, clock.now());
  }

  /// Selfie dari kamera depan, atau dari galeri bila perangkat tidak punya
  /// kamera (simulator, hanya build debug / mode mock).
  Future<Uint8List?> _selfie({required bool fromGallery}) async {
    if (!fromGallery) return (await _camera!.takePicture()).readAsBytes();
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1200,
      maxHeight: 1200,
    );
    return file?.readAsBytes();
  }

  void _fail(String message) => setState(() {
    _error = message;
    _errorNeedsSettings = false;
    _step = _Step.camera;
  });

  Future<void> _captureAndSubmit({bool fromGallery = false}) async {
    final user = ref.read(authControllerProvider).user!;
    final geo = _geo!;
    if (!user.hasFace) {
      _fail(
        'Foto wajah kamu belum didaftarkan. Minta admin menambahkan foto '
        'wajah kamu di menu Karyawan.',
      );
      return;
    }
    final blocked = await _scheduleBlock();
    if (blocked != null) {
      _fail(blocked);
      return;
    }
    final Uint8List? photo;
    try {
      photo = await _selfie(fromGallery: fromGallery);
    } catch (e) {
      _fail('Gagal mengambil foto: $e');
      return;
    }
    if (photo == null) return;

    setState(() => _step = _Step.verifying);
    final FaceAnalysis selfie;
    final FaceVerdict verdict;
    try {
      final reference = _reference ??= await ref
          .read(attendanceRepositoryProvider)
          .myFaceReference();
      if (reference == null) {
        _fail(
          'Foto wajah kamu belum didaftarkan. Minta admin menambahkan foto '
          'wajah kamu di menu Karyawan.',
        );
        return;
      }
      selfie = await ref.read(faceEngineProvider).analyze(photo);
      verdict = evaluateFace(selfie.embedding, reference);
    } on FaceException catch (e) {
      _fail(e.message);
      return;
    } on AttendanceException catch (e) {
      _fail(e.message);
      return;
    } catch (e) {
      _fail('Gagal mencocokkan wajah: $e');
      return;
    }
    if (verdict is! FaceAccepted) {
      _fail(verdict.message);
      return;
    }

    setState(() => _step = _Step.submitting);
    try {
      final saved = await ref
          .read(attendanceRepositoryProvider)
          .submit(
            ClockEvent(
              companyId: user.company.id,
              employeeCode: user.employeeCode!,
              type: widget.type,
              timestamp: DateTime.now(),
              latitude: geo.position.latitude,
              longitude: geo.position.longitude,
              distanceMeters: geo.distanceMeters,
            ),
            photo: photo,
            faceEmbedding: selfie.embedding,
          );
      if (!mounted) return;
      _stopCamera();
      await Navigator.of(context).push(
        PageRouteBuilder<void>(
          fullscreenDialog: true,
          pageBuilder: (_, _, _) => AttendanceSlipPage(
            event: saved,
            name: user.name,
            schedule: user.company.schedule,
          ),
          transitionsBuilder: (_, a, _, child) =>
              FadeTransition(opacity: a, child: child),
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on AttendanceException catch (e) {
      _fail(e.message);
    } catch (e) {
      _fail('Gagal mengirim absen: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.type == ClockType.clockIn
        ? 'Absen Masuk'
        : 'Absen Pulang';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Padding(padding: const EdgeInsets.all(20), child: _body()),
      ),
    );
  }

  Widget _body() {
    if (_error != null) {
      return _Message(
        icon: Icons.error_outline,
        kind: MsgKind.bad,
        text: _error!,
        actions: [
          if (_errorNeedsSettings)
            OutlinedButton(
              onPressed: () => ref.read(locationServiceProvider).openSettings(),
              child: const Text('Buka Pengaturan'),
            ),
          FilledButton(
            onPressed: _checkLocation,
            child: const Text('Coba lagi'),
          ),
        ],
      );
    }

    switch (_step) {
      case _Step.locating:
        return const _Message(
          icon: Icons.my_location,
          text: 'Mengecek lokasi kamu…',
          loading: true,
        );
      case _Step.outside:
        final g = _geo!;
        return _Message(
          icon: Icons.location_off,
          kind: MsgKind.warn,
          text:
              'Kamu berada ${g.distanceMeters.round()} m dari ${g.office.name}. '
              'Absen hanya bisa dalam radius ${g.office.radiusMeters.round()} m.',
          actions: [
            FilledButton(
              onPressed: _checkLocation,
              child: const Text('Cek ulang'),
            ),
          ],
        );
      case _Step.verifying:
        return const _Message(
          icon: Icons.face,
          text: 'Mencocokkan wajah…',
          loading: true,
        );
      case _Step.submitting:
        return const _Message(
          icon: Icons.cloud_upload,
          text: 'Mengirim absen…',
          loading: true,
        );
      case _Step.camera:
        break;
    }

    final geo = _geo!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MsgBlock(
          'Di dalam area ${geo.office.name} · ${geo.distanceMeters.round()} m dari titik kantor.',
          kind: MsgKind.ok,
        ),
        const SizedBox(height: 16),
        // Baris telemetri mono di atas kamera, seperti halaman kamera web.
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Text(
                'KAMERA DEPAN',
                style: Raiku.label(color: Raiku.muted, weight: FontWeight.w500),
              ),
              const Spacer(),
              ServerTimeText(
                schedule: ref
                    .watch(authControllerProvider)
                    .user!
                    .company
                    .schedule,
                style: Raiku.label(color: Raiku.muted, weight: FontWeight.w500),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            decoration: Raiku.box(color: Colors.black),
            clipBehavior: Clip.antiAlias,
            child: _noCamera
                ? Center(
                    child: Text(
                      'KAMERA TIDAK TERSEDIA DI PERANGKAT INI',
                      textAlign: TextAlign.center,
                      style: Raiku.label(
                        color: Colors.white70,
                        weight: FontWeight.w500,
                      ),
                    ),
                  )
                : _camera == null
                ? const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  )
                : Center(child: CameraPreview(_camera!)),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: Raiku.box(color: Raiku.signal),
          child: const Text(
            'Hadapkan wajah ke kamera, lepas masker dan kacamata hitam.',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: Raiku.ink,
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_noCamera && (AppConfig.useMock || kDebugMode))
          // Simulator tidak punya kamera: pilih selfie dari galeri. Wajah
          // tetap dicocokkan. Hanya ada di build debug / mode mock.
          OutlinedButton.icon(
            onPressed: () => _captureAndSubmit(fromGallery: true),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Pilih selfie dari galeri (debug)'),
          )
        else
          FilledButton.icon(
            onPressed: _camera == null ? null : _captureAndSubmit,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('Ambil foto & absen'),
          ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.text,
    this.actions = const [],
    this.loading = false,
    this.kind = MsgKind.info,
  });
  final IconData icon;
  final String text;
  final List<Widget> actions;
  final bool loading;
  final MsgKind kind;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: loading
              ? const SizedBox.square(
                  dimension: 36,
                  child: CircularProgressIndicator(strokeWidth: 3),
                )
              : Icon(
                  icon,
                  size: 40,
                  color: kind == MsgKind.bad ? Raiku.bad : Raiku.ink,
                ),
        ),
        const SizedBox(height: 16),
        loading
            ? Text(
                text.toUpperCase(),
                textAlign: TextAlign.center,
                style: Raiku.label(color: Raiku.muted, weight: FontWeight.w500),
              )
            : MsgBlock(text, kind: kind),
        const SizedBox(height: 16),
        for (final a in actions)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: a),
      ],
    );
  }
}
