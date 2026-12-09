import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/raiku_widgets.dart';
import '../../../services/face/face_engine.dart';

/// Ambil/unggah foto wajah karyawan dan langsung cek: harus ada tepat satu
/// wajah yang cukup besar. [onChanged] menerima embedding wajahnya (512
/// angka), atau null. Fotonya hanya ditampilkan di layar, tidak disimpan.
class FacePhotoField extends ConsumerStatefulWidget {
  const FacePhotoField({super.key, required this.onChanged});
  final ValueChanged<List<double>?> onChanged;

  @override
  ConsumerState<FacePhotoField> createState() => _FacePhotoFieldState();
}

class _FacePhotoFieldState extends ConsumerState<FacePhotoField> {
  Uint8List? _photo;
  bool _checking = false;
  (String, MsgKind)? _notice;

  Future<void> _pick(ImageSource source) async {
    final XFile? file;
    try {
      file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 90,
        preferredCameraDevice: CameraDevice.front,
      );
    } catch (e) {
      setState(() => _notice = ('Gagal membuka foto: $e', MsgKind.bad));
      return;
    }
    if (file == null) return;

    setState(() {
      _checking = true;
      _notice = null;
    });
    widget.onChanged(null);
    try {
      final jpeg = normalizePhoto(await file.readAsBytes());
      final face = await ref
          .read(faceEngineProvider)
          .analyze(jpeg, single: true);
      setState(() {
        _photo = jpeg;
        _notice = (
          'Wajah terdeteksi. Fotonya tidak disimpan; hanya pola wajahnya '
              '(angka) yang dipakai untuk mencocokkan selfie saat absen.',
          MsgKind.ok,
        );
      });
      widget.onChanged(face.embedding);
    } on FaceException catch (e) {
      setState(() {
        _photo = null;
        _notice = (e.message, MsgKind.bad);
      });
    } catch (e) {
      setState(() {
        _photo = null;
        _notice = ('Gagal memeriksa wajah: $e', MsgKind.bad);
      });
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: Container(
            decoration: Raiku.box(color: Raiku.paper),
            clipBehavior: Clip.antiAlias,
            child: _checking
                ? const Center(child: CircularProgressIndicator())
                : _photo != null
                ? Image.memory(_photo!, fit: BoxFit.cover)
                : Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.face_retouching_natural,
                          size: 48,
                          color: Raiku.muted,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'BELUM ADA FOTO WAJAH',
                          style: Raiku.label(
                            color: Raiku.muted,
                            weight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _checking ? null : () => _pick(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Ambil foto'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _checking ? null : () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.upload_outlined),
                label: const Text('Unggah'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Wajah menghadap depan, terang, tanpa masker atau kacamata hitam, '
          'hanya satu orang di foto.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (_notice != null) ...[
          const SizedBox(height: 12),
          MsgBlock(_notice!.$1, kind: _notice!.$2),
        ],
      ],
    );
  }
}
