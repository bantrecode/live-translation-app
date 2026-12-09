import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/ai/gemini.dart';

void main() {
  test('pcmToWav writes a valid 16 kHz mono 16-bit header and the samples', () {
    final wav = pcmToWav(Int16List.fromList([1, -2, 300]));
    final b = ByteData.sublistView(wav);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');
    expect(b.getUint32(24, Endian.little), 16000);
    expect(b.getUint16(22, Endian.little), 1);
    expect(b.getUint16(34, Endian.little), 16);
    expect(b.getUint32(40, Endian.little), 6);
    expect(b.getUint32(4, Endian.little), wav.length - 8);
    expect([b.getInt16(44, Endian.little), b.getInt16(46, Endian.little), b.getInt16(48, Endian.little)], [1, -2, 300]);
  });

  test('isNoiseTranscript drops fillers and stutters but keeps real short answers', () {
    for (final noise in ['', '.', 'ừm...', 'Hmm.', 'dê dê dê dê', 'No no no no no no', 'a']) {
      expect(isNoiseTranscript(noise), isTrue, reason: '"$noise"');
    }
    for (final real in ['Không', 'Dạ.', 'Yes.', 'Xin chào mọi người.', 'Hello everyone. Today we start.', 'Tôi nghĩ vậy, vậy thôi', 'Okay, got it']) {
      expect(isNoiseTranscript(real), isFalse, reason: '"$real"');
    }
  });

  test('cleanTranscript drops notes in brackets and wrapping quotes', () {
    expect(cleanTranscript('[no speech]'), '');
    expect(cleanTranscript('  "Xin chào mọi người."  '), 'Xin chào mọi người.');
    expect(cleanTranscript('Hello (laughs) everyone'), 'Hello everyone');
    expect(cleanTranscript(''), '');
  });
}
