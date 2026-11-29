import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/config/config.dart';
import 'package:live_translation/core/audio/segmenter.dart';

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

  test('respects custom endSilenceSec (1000ms delay prevents premature cutting)', () {
    final clock = Stopwatch()..start();
    // 10 blocks of 1600 samples = 1 second. Each block is 100ms.
    final seg = Segmenter(clock, endSilenceSec: 1.0, minSpeechSec: 0.5);
    final speech = Int16List.fromList(List.filled(1600, 3000));
    final silence = Int16List(1600);

    // Feed 8 blocks of speech (0.8s)
    for (var i = 0; i < 8; i++) {
      seg.feed(speech);
    }

    // Feed 8 blocks of silence (0.8s) -> with endSilenceSec = 1.0, this should NOT finish yet
    Segment? cut;
    for (var i = 0; i < 8; i++) {
      final s = seg.feed(silence);
      if (s != null) cut = s;
    }
    expect(cut, isNull, reason: '0.8s of silence should not cut when endSilenceSec is 1.0s');

    // Feed 2 more blocks of silence (total 1.0s) -> now it should cut
    for (var i = 0; i < 2; i++) {
      final s = seg.feed(silence);
      if (s != null) cut = s;
    }
    expect(cut, isNotNull, reason: '1.0s of silence should cut');
  });

  test('respects custom minSpeechSec (0.8s filters out short utterances in face-to-face)', () {
    final clock = Stopwatch()..start();
    final seg = Segmenter(clock, endSilenceSec: 0.8, minSpeechSec: 0.8);
    final speech = Int16List.fromList(List.filled(1600, 3000));
    final silence = Int16List(1600);

    // Feed 5 blocks of speech (0.5s speech)
    for (var i = 0; i < 5; i++) {
      seg.feed(speech);
    }
    // Feed 10 blocks of silence (1.0s silence)
    Segment? cut;
    for (var i = 0; i < 10; i++) {
      final s = seg.feed(silence);
      if (s != null) cut = s;
    }
    // Speech was 0.5s < minSpeechSec 0.8s -> should be discarded
    expect(cut, isNull);
  });
}
