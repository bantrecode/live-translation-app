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

  test('hard limit cuts at the quietest gap and carries the rest over (not mid-word)', () {
    final seg = Segmenter(Stopwatch()..start(), endSilenceSec: 0.8, minSpeechSec: 0.3, maxSegmentSec: 10.0);
    final speech = Int16List.fromList(List.filled(1600, 3000));
    final dip = Int16List.fromList(List.filled(1600, 400)); // quiet but still above the 250 threshold
    final out = <Segment>[];
    // 12 s of unbroken speech, one breath (dip) 8.8 s in
    for (var i = 0; i < 120; i++) {
      final s = seg.feed(i == 88 ? dip : speech);
      if (s != null) out.add(s);
    }
    expect(out.length, 1, reason: 'cut once at the 10 s limit');
    expect(out.first.samples.length / sampleRate, closeTo(8.9, 0.11), reason: 'cut right after the quiet block, not at 10.0 s');
    // the carried-over audio is not lost: it comes out when the speaker stops
    for (var i = 0; i < 10; i++) {
      final s = seg.feed(Int16List(1600));
      if (s != null) out.add(s);
    }
    expect(out.length, 2);
    final total = out.fold<int>(0, (a, s) => a + s.samples.length) / sampleRate;
    expect(total, closeTo(12.0 + 0.8, 0.25));
    expect(out[1].start, closeTo(out[0].start + out[0].samples.length / sampleRate, 0.05));
  });

  test('a segment carries the RMS of the raw capture', () {
    final seg = Segmenter(Stopwatch()..start(), minSpeechSec: 0.3);
    Segment? cut;
    for (var i = 0; i < 5; i++) {
      seg.feed(Int16List.fromList(List.filled(1600, 3000)));
    }
    for (var i = 0; i < 10; i++) {
      cut ??= seg.feed(Int16List(1600));
    }
    expect(cut, isNotNull);
    expect(cut!.rms, greaterThan(1500));
    expect(cut.rms, lessThan(3000));
  });

  test('a short breath pause cuts a long sentence early instead of waiting for the hard limit', () {
    final seg = Segmenter(Stopwatch()..start(), endSilenceSec: 0.8, minSpeechSec: 0.3, maxSegmentSec: 10.0);
    final speech = Int16List.fromList(List.filled(1600, 3000));
    Segment? cut;
    for (var i = 0; i < 70; i++) {
      seg.feed(speech); // 7 s, past 60% of the limit
    }
    for (var i = 0; i < 2; i++) {
      cut ??= seg.feed(Int16List(1600)); // 0.2 s pause
    }
    expect(cut, isNotNull);
    expect(cut!.samples.length / sampleRate, closeTo(7.2, 0.11));
  });

  test('a 0.2 s pause in a short sentence does not cut it', () {
    final seg = Segmenter(Stopwatch()..start(), endSilenceSec: 0.8, minSpeechSec: 0.3, maxSegmentSec: 10.0);
    final speech = Int16List.fromList(List.filled(1600, 3000));
    Segment? cut;
    for (var i = 0; i < 30; i++) {
      seg.feed(speech);
    }
    for (var i = 0; i < 2; i++) {
      cut ??= seg.feed(Int16List(1600));
    }
    expect(cut, isNull);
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
