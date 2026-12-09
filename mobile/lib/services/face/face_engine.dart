import 'package:flutter/foundation.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

import '../../core/config/app_config.dart';
import 'face_math.dart';

/// Wajah tidak bisa dipakai (tidak ada, lebih dari satu, terlalu kecil, ...).
/// Pesannya ditampilkan apa adanya ke pengguna.
class FaceException implements Exception {
  const FaceException(this.message);
  final String message;
  @override
  String toString() => message;
}

class FaceAnalysis {
  const FaceAnalysis(this.embedding, this.face, this.faceCount);
  final Float32List embedding;
  final DetectedFace face;

  /// Jumlah wajah yang terdeteksi di foto.
  final int faceCount;
}

/// Hasil pencocokan selfie dengan foto wajah terdaftar.
class FaceMatch {
  const FaceMatch(this.similarity);

  /// Kemiripan kosinus (-1..1); di atas [AppConfig.faceMatchThreshold] = cocok.
  final double similarity;
  bool get matches => similarity >= AppConfig.faceMatchThreshold;
  int get percent => (similarity.clamp(0, 1) * 100).round();
}

/// Pengenalan wajah di perangkat: deteksi wajah (SCRFD `det_500m`) lalu
/// embedding (ArcFace MobileFaceNet `w600k_mbf`), keduanya dari paket model
/// InsightFace `buffalo_s`. Jalan di Android, iOS, dan web (onnxruntime-web).
class FaceEngine {
  static const _detAsset = 'assets/models/det_500m.onnx';
  static const _recAsset = 'assets/models/w600k_mbf.onnx';

  /// Foto lebih besar dari ini diperkecil dulu supaya cepat.
  static const _maxSide = 960;

  /// Lebar wajah minimal, relatif terhadap sisi pendek foto.
  static const _minFaceRatio = 0.15;

  Future<(OrtSession, OrtSession)>? _sessions;

  Future<(OrtSession, OrtSession)> _load() => _sessions ??= () async {
    final ort = OnnxRuntime();
    // Di web, model diunduh browser dari folder aset build (assets/assets/...).
    Future<OrtSession> open(String asset) => kIsWeb
        ? ort.createSession('assets/$asset')
        : ort.createSessionFromAsset(asset);
    final det = await open(_detAsset);
    final rec = await open(_recAsset);
    return (det, rec);
  }();

  /// Muat model lebih awal supaya absen pertama tidak lambat.
  Future<void> warmUp() => _load();

  /// Cari wajah di [jpeg] dan hitung embedding-nya.
  ///
  /// [single]: tolak foto dengan lebih dari satu wajah (untuk foto
  /// terdaftar). Kalau false, wajah terbesar yang dipakai (selfie mungkin
  /// menangkap orang lain di belakang).
  Future<FaceAnalysis> analyze(Uint8List jpeg, {bool single = false}) async {
    var image = img.decodeImage(jpeg);
    if (image == null) throw const FaceException('Foto tidak bisa dibaca.');
    image = img.bakeOrientation(image);
    final longest = image.width > image.height ? image.width : image.height;
    if (longest > _maxSide) {
      image = image.width >= image.height
          ? img.copyResize(image, width: _maxSide)
          : img.copyResize(image, height: _maxSide);
    }

    final (det, rec) = await _load();
    final faces = await _detect(det, image);
    if (faces.isEmpty) {
      throw const FaceException(
        'Wajah tidak terlihat. Pastikan wajah menghadap kamera, cukup terang, '
        'dan tidak tertutup masker.',
      );
    }
    faces.sort((a, b) => b.area.compareTo(a.area));
    final face = faces.first;
    if (single && faces.length > 1 && faces[1].area > face.area * 0.2) {
      throw FaceException(
        'Ada ${faces.length} wajah di foto. Foto wajah karyawan harus berisi '
        'satu orang saja.',
      );
    }
    final shortSide = image.width < image.height ? image.width : image.height;
    if (face.width < shortSide * _minFaceRatio) {
      throw const FaceException(
        'Wajah terlalu kecil atau terlalu jauh. Dekatkan wajah ke kamera.',
      );
    }

    final input = await OrtValue.fromList(
      alignedFaceTensor(image, face.landmarks),
      [1, 3, 112, 112],
    );
    try {
      final out = await rec.run({rec.inputNames.first: input});
      final value = out.values.first;
      final raw = await value.asFlattenedList();
      for (final v in out.values) {
        await v.dispose();
      }
      return FaceAnalysis(
        l2normalize([for (final x in raw) (x as num).toDouble()]),
        face,
        faces.length,
      );
    } finally {
      await input.dispose();
    }
  }

  Future<List<DetectedFace>> _detect(OrtSession det, img.Image image) async {
    final prepared = detInput(image);
    final input = await OrtValue.fromList(prepared.tensor, [
      1,
      3,
      detSize,
      detSize,
    ]);
    try {
      final out = await det.run({det.inputNames.first: input});
      // Urutan output model: skor, kotak, titik (masing-masing stride 8/16/32).
      final lists = <Float32List>[];
      for (final name in det.outputNames) {
        final raw = await out[name]!.asFlattenedList();
        lists.add(
          Float32List.fromList([for (final x in raw) (x as num).toDouble()]),
        );
      }
      for (final v in out.values) {
        await v.dispose();
      }
      return decodeDetections(lists, prepared.scale);
    } finally {
      await input.dispose();
    }
  }

  /// Bandingkan [selfie] dengan [reference] (foto wajah terdaftar).
  Future<FaceMatch> verify(Uint8List selfie, Uint8List reference) async {
    final ref = await analyze(reference);
    final now = await analyze(selfie);
    return FaceMatch(cosine(ref.embedding, now.embedding));
  }
}

/// Ubah foto apa pun (HEIC sudah dikonversi image_picker, PNG, JPEG besar)
/// jadi JPEG tegak maksimal 800 px, supaya kecil diunggah dan diterima
/// bucket `faces` (hanya JPEG).
Uint8List normalizePhoto(Uint8List bytes, {int maxSide = 800}) {
  var image = img.decodeImage(bytes);
  if (image == null) throw const FaceException('Foto tidak bisa dibaca.');
  image = img.bakeOrientation(image);
  if (image.width > maxSide || image.height > maxSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: maxSide)
        : img.copyResize(image, height: maxSide);
  }
  return img.encodeJpg(image, quality: 88);
}

final faceEngineProvider = Provider<FaceEngine>((ref) => FaceEngine());
