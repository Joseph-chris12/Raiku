import 'dart:math' as math;

/// Aturan pencocokan wajah saat absen.
///
/// Foto wajah tidak disimpan (data biometrik: simpan seperlunya). Yang
/// disimpan hanya embedding, yaitu 512 angka hasil model wajah:
/// - satu dari foto pendaftaran (diambil admin, fotonya langsung dibuang),
/// - satu per absen yang diterima, hanya selama [FacePolicy.window]. Dari
///   embedding absen terbaru inilah wajah "dipelajari ulang", jadi tetap
///   cocok walau penampilan berubah pelan-pelan (rambut, berat badan, umur).
///
/// Angka di sini SAMA dengan fungsi database `private.verify_attendance_face`
/// (`supabase/migrations/20261209000300_face_templates.sql`), yang memeriksa
/// ulang setiap absen. Kalau diubah, ubah keduanya.
abstract final class FacePolicy {
  /// Kemiripan minimal agar wajah dianggap orang yang sama.
  static const matchThreshold = 0.40;

  /// Absen dengan kemiripan setinggi ini ikut dipakai untuk belajar ulang.
  /// Lebih ketat dari [matchThreshold] supaya wajah orang lain yang lolos
  /// tipis tidak ikut "diajarkan".
  static const learnThreshold = 0.50;

  /// Selfie semirip ini dengan absen sebelumnya dianggap foto yang sama
  /// (dipakai ulang, diedit, atau difoto ulang dari layar). Foto yang sama
  /// setelah dikompres, diperkecil, dicerahkan, atau dibalik: 0,94-0,996.
  static const duplicateThreshold = 0.93;

  /// Lama embedding dan foto selfie absen disimpan sebelum dihapus otomatis.
  static const window = Duration(days: 30);

  static const embeddingSize = 512;
}

/// Embedding dari satu absen yang diterima.
class FaceSample {
  const FaceSample(this.embedding, this.at, {this.score});
  final List<double> embedding;
  final DateTime at;

  /// Kemiripan saat absen itu diterima.
  final double? score;
}

/// Data pembanding wajah satu karyawan.
class FaceReference {
  const FaceReference({
    required this.anchor,
    required this.since,
    this.recent = const [],
  });

  /// Embedding dari foto pendaftaran.
  final List<double> anchor;

  /// Kapan foto wajah terakhir didaftarkan/diganti admin. Absen sebelum ini
  /// tidak dipakai untuk belajar (bisa jadi wajah lama yang salah).
  final DateTime since;

  /// Absen yang diterima dalam [FacePolicy.window] terakhir.
  final List<FaceSample> recent;
}

sealed class FaceVerdict {
  const FaceVerdict(this.similarity);
  final double similarity;
  int get percent => (similarity.clamp(0, 1) * 100).round();
  String get message;
}

class FaceAccepted extends FaceVerdict {
  const FaceAccepted(super.similarity);
  @override
  String get message => 'Wajah cocok $percent%.';
}

class FaceMismatch extends FaceVerdict {
  const FaceMismatch(super.similarity);
  @override
  String get message =>
      'Wajah tidak cocok dengan foto terdaftar (kemiripan $percent%). '
      'Absen harus dilakukan oleh karyawan yang bersangkutan.';
}

class FaceDuplicate extends FaceVerdict {
  const FaceDuplicate(super.similarity);
  @override
  String get message =>
      'Foto ini sama dengan absen sebelumnya (kemiripan $percent%). '
      'Ambil selfie baru langsung dari kamera.';
}

/// Kemiripan kosinus dua embedding (-1..1).
double similarity(List<double> a, List<double> b) {
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < a.length && i < b.length; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na == 0 || nb == 0) return 0;
  return dot / (math.sqrt(na) * math.sqrt(nb));
}

/// Nilai [selfie] terhadap [reference]: tolak bila sama dengan absen
/// sebelumnya, lalu cocokkan dengan foto pendaftaran dan absen terbaru.
FaceVerdict evaluateFace(
  List<double> selfie,
  FaceReference reference, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final recent = [
    for (final s in reference.recent)
      if (at.difference(s.at) < FacePolicy.window) s,
  ];

  var duplicate = -1.0;
  for (final s in recent) {
    duplicate = math.max(duplicate, similarity(selfie, s.embedding));
  }
  if (duplicate >= FacePolicy.duplicateThreshold) {
    return FaceDuplicate(duplicate);
  }

  var score = similarity(selfie, reference.anchor);
  for (final s in recent) {
    if (!s.at.isBefore(reference.since) &&
        (s.score ?? 0) >= FacePolicy.learnThreshold) {
      score = math.max(score, similarity(selfie, s.embedding));
    }
  }
  return score >= FacePolicy.matchThreshold
      ? FaceAccepted(score)
      : FaceMismatch(score);
}

/// Embedding dari JSON (array angka), atau null bila bukan embedding sah.
List<double>? embeddingFromJson(Object? v) {
  if (v is! List || v.length != FacePolicy.embeddingSize) return null;
  return [for (final x in v) (x as num).toDouble()];
}
