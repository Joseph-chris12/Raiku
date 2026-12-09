import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Bagian matematis pengenalan wajah, tanpa model: menyiapkan input,
/// membaca output detektor SCRFD, menyejajarkan wajah, dan membandingkan
/// embedding ArcFace. Sama persis dengan pipeline InsightFace (`buffalo_s`)
/// yang dipakai server Raiku, supaya hasilnya bisa dibandingkan.

/// Ukuran input detektor (persegi, gambar di-letterbox ke kiri atas).
const detSize = 640;
const _strides = [8, 16, 32];
const _anchorsPerCell = 2;

/// Titik mata kiri, mata kanan, hidung, sudut mulut kiri dan kanan pada wajah
/// 112x112 yang sudah sejajar (template ArcFace).
const arcfaceTemplate = <List<double>>[
  [38.2946, 51.6963],
  [73.5318, 51.5014],
  [56.0252, 71.7366],
  [41.5493, 92.3655],
  [70.7299, 92.2041],
];

class DetectedFace {
  const DetectedFace(this.score, this.box, this.landmarks);
  final double score;

  /// x1, y1, x2, y2 dalam piksel gambar asli.
  final List<double> box;

  /// 5 titik (x, y) dalam piksel gambar asli.
  final List<List<double>> landmarks;

  double get width => box[2] - box[0];
  double get height => box[3] - box[1];
  double get area => width * height;
}

/// Gambar yang sudah di-letterbox untuk detektor, plus skalanya.
class DetInput {
  const DetInput(this.tensor, this.scale);

  /// NCHW float32, RGB, (v - 127.5) / 128.
  final Float32List tensor;
  final double scale;
}

DetInput detInput(img.Image image, {int size = detSize}) {
  final scale = math.min(size / image.width, size / image.height);
  final w = (image.width * scale).round();
  final h = (image.height * scale).round();
  final resized = img.copyResize(
    image,
    width: w,
    height: h,
    interpolation: img.Interpolation.linear,
  );
  final plane = size * size;
  // Area di luar gambar bernilai piksel 0, sama seperti InsightFace.
  final t = Float32List(3 * plane)..fillRange(0, 3 * plane, -127.5 / 128);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = resized.getPixel(x, y);
      final i = y * size + x;
      t[i] = (p.r - 127.5) / 128;
      t[plane + i] = (p.g - 127.5) / 128;
      t[2 * plane + i] = (p.b - 127.5) / 128;
    }
  }
  return DetInput(t, scale);
}

/// Baca output SCRFD. [outputs] berurutan: skor stride 8/16/32, kotak
/// stride 8/16/32, titik stride 8/16/32 (urutan output model `det_500m`).
List<DetectedFace> decodeDetections(
  List<Float32List> outputs,
  double scale, {
  int size = detSize,
  double threshold = 0.5,
  double nmsIou = 0.4,
}) {
  final faces = <DetectedFace>[];
  for (var s = 0; s < _strides.length; s++) {
    final stride = _strides[s];
    final scores = outputs[s];
    final boxes = outputs[s + 3];
    final kps = outputs[s + 6];
    final grid = size ~/ stride;
    for (var j = 0; j < scores.length; j++) {
      final score = scores[j];
      if (score < threshold) continue;
      final cell = j ~/ _anchorsPerCell;
      final cx = (cell % grid) * stride.toDouble();
      final cy = (cell ~/ grid) * stride.toDouble();
      final b = j * 4;
      final box = [
        (cx - boxes[b] * stride) / scale,
        (cy - boxes[b + 1] * stride) / scale,
        (cx + boxes[b + 2] * stride) / scale,
        (cy + boxes[b + 3] * stride) / scale,
      ];
      final k = j * 10;
      final landmarks = [
        for (var p = 0; p < 5; p++)
          [
            (cx + kps[k + 2 * p] * stride) / scale,
            (cy + kps[k + 2 * p + 1] * stride) / scale,
          ],
      ];
      faces.add(DetectedFace(score, box, landmarks));
    }
  }
  faces.sort((a, b) => b.score.compareTo(a.score));
  final keep = <DetectedFace>[];
  for (final f in faces) {
    if (keep.every((k) => _iou(f.box, k.box) <= nmsIou)) keep.add(f);
  }
  return keep;
}

double _iou(List<double> a, List<double> b) {
  final ix = math.max(0.0, math.min(a[2], b[2]) - math.max(a[0], b[0]));
  final iy = math.max(0.0, math.min(a[3], b[3]) - math.max(a[1], b[1]));
  final inter = ix * iy;
  final union =
      (a[2] - a[0]) * (a[3] - a[1]) + (b[2] - b[0]) * (b[3] - b[1]) - inter;
  return union <= 0 ? 0 : inter / union;
}

/// Transformasi similaritas (Umeyama) dari [src] ke [dst]: matriks 2x3
/// `[a, -b, tx, b, a, ty]` (skala + rotasi + geser, tanpa cermin).
List<double> similarityTransform(
  List<List<double>> src,
  List<List<double>> dst,
) {
  final n = src.length;
  var msx = 0.0, msy = 0.0, mdx = 0.0, mdy = 0.0;
  for (var i = 0; i < n; i++) {
    msx += src[i][0];
    msy += src[i][1];
    mdx += dst[i][0];
    mdy += dst[i][1];
  }
  msx /= n;
  msy /= n;
  mdx /= n;
  mdy /= n;
  // Solusi tertutup untuk 2D: a = Σ(s·d)/Σ|s|², b = Σ(s×d)/Σ|s|².
  var dot = 0.0, cross = 0.0, norm = 0.0;
  for (var i = 0; i < n; i++) {
    final sx = src[i][0] - msx, sy = src[i][1] - msy;
    final dx = dst[i][0] - mdx, dy = dst[i][1] - mdy;
    dot += sx * dx + sy * dy;
    cross += sx * dy - sy * dx;
    norm += sx * sx + sy * sy;
  }
  final a = dot / norm, b = cross / norm;
  return [a, -b, mdx - (a * msx - b * msy), b, a, mdy - (b * msx + a * msy)];
}

/// Potong wajah 112x112 yang sejajar dan ubah jadi input ArcFace:
/// NCHW float32, RGB, (v - 127.5) / 127.5. Sampling bilinear, area di luar
/// gambar bernilai 0 (sama dengan `cv2.warpAffine`).
Float32List alignedFaceTensor(img.Image image, List<List<double>> landmarks) {
  final m = similarityTransform(landmarks, arcfaceTemplate);
  // Balikkan transformasi: untuk tiap piksel tujuan cari piksel asalnya.
  final det = m[0] * m[4] - m[1] * m[3];
  final ia = m[4] / det, ib = -m[1] / det;
  final ic = -m[3] / det, id = m[0] / det;
  final itx = -(ia * m[2] + ib * m[5]);
  final ity = -(ic * m[2] + id * m[5]);

  const size = 112, plane = size * size;
  final t = Float32List(3 * plane);
  final w = image.width, h = image.height;
  double px(int x, int y, int c) {
    if (x < 0 || y < 0 || x >= w || y >= h) return 0;
    final p = image.getPixel(x, y);
    return (c == 0 ? p.r : (c == 1 ? p.g : p.b)).toDouble();
  }

  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final sx = ia * x + ib * y + itx;
      final sy = ic * x + id * y + ity;
      final x0 = sx.floor(), y0 = sy.floor();
      final fx = sx - x0, fy = sy - y0;
      for (var c = 0; c < 3; c++) {
        final v =
            px(x0, y0, c) * (1 - fx) * (1 - fy) +
            px(x0 + 1, y0, c) * fx * (1 - fy) +
            px(x0, y0 + 1, c) * (1 - fx) * fy +
            px(x0 + 1, y0 + 1, c) * fx * fy;
        t[c * plane + y * size + x] = (v - 127.5) / 127.5;
      }
    }
  }
  return t;
}

Float32List l2normalize(List<double> v) {
  var s = 0.0;
  for (final x in v) {
    s += x * x;
  }
  final n = math.sqrt(s);
  return Float32List.fromList([for (final x in v) x / n]);
}

/// Kemiripan kosinus dua embedding yang sudah dinormalisasi (-1..1).
double cosine(Float32List a, Float32List b) {
  var s = 0.0;
  for (var i = 0; i < a.length; i++) {
    s += a[i] * b[i];
  }
  return s;
}
