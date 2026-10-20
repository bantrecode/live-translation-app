import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/config.dart';
import 'package:live_translation/core/segmenter.dart';

void main() {
  test('cuts one segment after speech followed by silence', () {
    final clock = Stopwatch()..start();
    final seg = Segmenter(clock);
    final rng = Random(1);
    Int16List noise() => Int16List.fromList(List.generate(1600, (_) => (rng.nextInt(4000) - 2000)));
    final silence = Int16List(1600);
    final out = <Segment>[];
    for (final b in [silence, silence, silence, ...List.generate(10, (_) => noise()), ...List.filled(12, silence)]) {
      final s = seg.feed(b);
      if (s != null) out.add(s);
    }
    expect(out.length, 1);
    expect(out.first.samples.length / sampleRate, greaterThan(1.0));
  });

  test('ignores a blip shorter than the minimum', () {
    final seg = Segmenter(Stopwatch()..start());
    final blip = Int16List.fromList(List.filled(1600, 3000));
    final out = <Segment>[];
    for (final b in [blip, ...List.filled(14, Int16List(1600))]) {
      final s = seg.feed(b);
      if (s != null) out.add(s);
    }
    expect(out, isEmpty);
  });

  test('reports loud audio in a time window (used to drop speaker echo)', () async {
    final clock = Stopwatch()..start();
    final seg = Segmenter(clock);
    seg.feed(Int16List.fromList(List.filled(1600, 3000)));
    final now = clock.elapsedMilliseconds / 1000;
    expect(seg.wasLoudBetween(now - 0.5, now + 0.5), isTrue);
    expect(seg.wasLoudBetween(now + 5, now + 6), isFalse);
  });
}
