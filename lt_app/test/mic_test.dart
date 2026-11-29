import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/audio/segmenter.dart';

Int16List tone(double rms, {int n = 1600, int seed = 1}) {
  final r = Random(seed);
  // uniform noise scaled so the RMS is about [rms]
  final amp = rms * sqrt(3);
  return Int16List.fromList(List.generate(n, (_) => ((r.nextDouble() * 2 - 1) * amp).round()));
}

void main() {
  test('quiet speech (RMS ~150) is caught with the microphone threshold but missed at the system one', () {
    List<Segment> run(double threshold) {
      final seg = Segmenter(Stopwatch()..start(), speechRms: threshold);
      final out = <Segment>[];
      for (final b in [...List.filled(3, Int16List(1600)), ...List.generate(10, (i) => tone(150, seed: i)), ...List.filled(12, Int16List(1600))]) {
        final s = seg.feed(b);
        if (s != null) out.add(s);
      }
      return out;
    }

    expect(run(100), hasLength(1));
    expect(run(250), isEmpty);
  });

  test('adaptive threshold ignores steady room noise but still hears speech above it', () {
    final seg = Segmenter(Stopwatch()..start(), speechRms: 100, adaptive: true);
    final out = <Segment>[];
    void feed(Int16List b) {
      final s = seg.feed(b);
      if (s != null) out.add(s);
    }

    // 4 s of steady noise at RMS 150 (above the base threshold of 100): the floor rises, so no segment
    for (var i = 0; i < 40; i++) {
      feed(tone(150, seed: i));
    }
    for (var i = 0; i < 12; i++) {
      feed(Int16List(1600));
    }
    expect(out, isEmpty, reason: 'steady noise must not be treated as speech once the floor is learned');

    // then real speech well above the noise
    for (var i = 0; i < 10; i++) {
      feed(tone(1500, seed: 100 + i));
    }
    for (var i = 0; i < 12; i++) {
      feed(Int16List(1600));
    }
    expect(out, hasLength(1));
  });

  test('normalizeGain lifts quiet audio, leaves loud audio alone, and never clips', () {
    final quiet = tone(150);
    final louder = normalizeGain(quiet);
    int peak(Int16List a) => a.map((v) => v.abs()).reduce(max);
    expect(peak(louder), greaterThan(peak(quiet) * 2));
    expect(peak(louder), lessThanOrEqualTo(32767));

    final loud = tone(12000);
    expect(identical(normalizeGain(loud), loud), isTrue);
    expect(normalizeGain(Int16List(100)), everyElement(0)); // silence stays silence
  });

  test('level meter is monotonic and shows quiet speech', () {
    expect(levelMeter(0), 0);
    expect(levelMeter(100), lessThan(levelMeter(1000)));
    expect(levelMeter(1000), lessThan(levelMeter(10000)));
    expect(levelMeter(100), greaterThan(0.2)); // a linear 100/4000 bar would be ~0.03
    expect(levelMeter(40000), lessThanOrEqualTo(1));
  });
}
