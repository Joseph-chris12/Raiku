import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:raiku_absen/services/face/face_math.dart';

/// Hasil Dart dibandingkan dengan pipeline InsightFace (Python, buffalo_s)
/// pada foto contoh yang sama. Fixture dibuat dengan cv2 + onnxruntime.
void main() {
  const dir = 'test/fixtures/face';
  final expected = jsonDecode(
    File('$dir/expected.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final faces = (expected['faces'] as List).cast<Map<String, dynamic>>();

  Float32List readF32(String name) {
    final bytes = File('$dir/$name').readAsBytesSync();
    return bytes.buffer.asFloat32List(bytes.offsetInBytes, bytes.length ~/ 4);
  }

  List<List<double>> points(Object? v) => [
    for (final p in v as List)
      [for (final x in p as List) (x as num).toDouble()],
  ];

  test('membaca output detektor sama dengan InsightFace', () {
    final flat = readF32('det320_outputs.bin');
    final outputs = <Float32List>[];
    var offset = 0;
    for (final shape in (expected['shapes'] as List).cast<List>()) {
      final n = (shape[0] as int) * (shape[1] as int);
      outputs.add(Float32List.sublistView(flat, offset, offset + n));
      offset += n;
    }
    final got = decodeDetections(
      outputs,
      (expected['scale'] as num).toDouble(),
      size: 320,
    );
    expect(got, hasLength(faces.length));
    for (var i = 0; i < faces.length; i++) {
      expect(got[i].score, closeTo(faces[i]['score'] as num, 1e-5));
      final box = [for (final x in faces[i]['box'] as List) (x as num)];
      for (var k = 0; k < 4; k++) {
        expect(got[i].box[k], closeTo(box[k], 1e-3));
      }
      final lm = points(faces[i]['landmarks']);
      for (var p = 0; p < 5; p++) {
        expect(got[i].landmarks[p][0], closeTo(lm[p][0], 1e-3));
        expect(got[i].landmarks[p][1], closeTo(lm[p][1], 1e-3));
      }
    }
  });

  test('transformasi penyejajaran sama dengan skimage', () {
    final m = similarityTransform(
      points(faces[0]['landmarks']),
      arcfaceTemplate,
    );
    final want = [for (final x in expected['matrix0'] as List) (x as num)];
    for (var i = 0; i < 6; i++) {
      expect(m[i], closeTo(want[i], 1e-4));
    }
  });

  test('potongan wajah 112x112 sama dengan cv2.warpAffine', () {
    final image = img.decodePng(File('$dir/group.png').readAsBytesSync())!;
    final got = alignedFaceTensor(image, points(faces[0]['landmarks']));
    final want = readF32('aligned0.bin');
    expect(got.length, want.length);
    var sum = 0.0, worst = 0.0;
    for (var i = 0; i < got.length; i++) {
      final d = (got[i] - want[i]).abs();
      sum += d;
      if (d > worst) worst = d;
    }
    // cv2 membulatkan koordinat sampling ke 1/32 piksel; selisihnya kecil.
    expect(sum / got.length, lessThan(0.01));
    expect(worst, lessThan(0.15));
  });

  test('input detektor: letterbox kiri atas, sisa bernilai piksel 0', () {
    final image = img.Image(width: 200, height: 100)
      ..clear(img.ColorRgb8(255, 255, 255));
    final input = detInput(image, size: 320);
    expect(input.scale, 1.6);
    const plane = 320 * 320;
    expect(input.tensor[0], closeTo((255 - 127.5) / 128, 1e-6));
    expect(input.tensor[319 * 320], closeTo(-127.5 / 128, 1e-6));
    expect(input.tensor[2 * plane + 10], closeTo((255 - 127.5) / 128, 1e-6));
  });

  test('kosinus embedding ternormalisasi', () {
    final a = l2normalize([3, 4]);
    expect(cosine(a, a), closeTo(1, 1e-6));
    expect(cosine(a, l2normalize([-4, 3])), closeTo(0, 1e-6));
  });
}
