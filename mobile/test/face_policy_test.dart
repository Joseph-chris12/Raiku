import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:raiku_absen/services/face/face_policy.dart';

List<double> vec(int seed) {
  final r = Random(seed);
  return List.generate(512, (_) => r.nextDouble() * 2 - 1);
}

List<double> blend(List<double> a, List<double> b, double w) => [
  for (var i = 0; i < a.length; i++) a[i] * (1 - w) + b[i] * w,
];

void main() {
  final now = DateTime(2026, 12, 9, 8);
  final anchor = vec(1);
  final registered = now.subtract(const Duration(days: 90));
  FaceReference ref(List<FaceSample> recent, {DateTime? since}) =>
      FaceReference(anchor: anchor, since: since ?? registered, recent: recent);

  test('cocok dengan foto pendaftaran, tolak orang lain', () {
    expect(
      evaluateFace(blend(anchor, vec(2), 0.4), ref([]), now: now),
      isA<FaceAccepted>(),
    );
    expect(evaluateFace(vec(3), ref([]), now: now), isA<FaceMismatch>());
  });

  test('belajar ulang dari absen terbaru yang skornya tinggi', () {
    // Wajah sudah berubah jauh dari foto pendaftaran...
    final changed = blend(anchor, vec(4), 0.75);
    expect(evaluateFace(changed, ref([]), now: now), isA<FaceMismatch>());
    // ...tapi mirip absen kemarin, yang dulu diterima dengan skor tinggi.
    final yesterday = blend(changed, vec(7), 0.45);
    final learned = ref([
      FaceSample(yesterday, now.subtract(const Duration(days: 1)), score: 0.6),
    ]);
    expect(evaluateFace(changed, learned, now: now), isA<FaceAccepted>());
  });

  test(
    'tidak belajar dari absen lama, skor rendah, atau sebelum daftar ulang',
    () {
      final changed = blend(anchor, vec(4), 0.75);
      final sample = blend(changed, vec(7), 0.45);
      for (final r in [
        ref([
          FaceSample(
            sample,
            now.subtract(const Duration(days: 31)),
            score: 0.9,
          ),
        ]),
        ref([
          FaceSample(
            sample,
            now.subtract(const Duration(days: 1)),
            score: 0.45,
          ),
        ]),
        ref([
          FaceSample(sample, now.subtract(const Duration(days: 2)), score: 0.9),
        ], since: now.subtract(const Duration(days: 1))),
      ]) {
        expect(evaluateFace(changed, r, now: now), isA<FaceMismatch>());
      }
    },
  );

  test('foto yang sama dengan absen sebelumnya ditolak', () {
    final selfie = blend(anchor, vec(5), 0.4);
    final r = ref([
      FaceSample(selfie, now.subtract(const Duration(hours: 9)), score: 0.7),
    ]);
    final v = evaluateFace(blend(selfie, vec(6), 0.05), r, now: now);
    expect(v, isA<FaceDuplicate>());
    expect(v.message, contains('sama dengan absen sebelumnya'));
    // Setelah lewat 30 hari, embedding lama sudah tidak dipakai.
    final old = ref([
      FaceSample(selfie, now.subtract(const Duration(days: 30)), score: 0.7),
    ]);
    expect(evaluateFace(selfie, old, now: now), isA<FaceAccepted>());
  });

  test('embedding dari JSON harus 512 angka', () {
    expect(embeddingFromJson([1, 2]), isNull);
    expect(embeddingFromJson('x'), isNull);
    expect(embeddingFromJson(List.filled(512, 1)), hasLength(512));
  });
}
