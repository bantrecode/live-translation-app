// ignore_for_file: avoid_print
// Simulates the face-to-face mode without the UI: a quiet Vietnamese sentence, a pause, then a quiet English
// one go through the mic pipeline (adaptive segmenter -> gain -> language detection -> English re-read).
// usage: dart run tool/face_to_face_check.dart <models-root> <vi.wav> <en.wav> <scale>
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:live_translation/core/audio/segmenter.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

sherpa.OfflineRecognizer make(String dir, String lang) {
  final files = Directory(dir).listSync(recursive: true).whereType<File>().map((f) => f.path.replaceAll(r'\', '/')).toList();
  String pick(String s) => files.firstWhere((p) => p.endsWith(s));
  return sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
    model: sherpa.OfflineModelConfig(
      whisper: sherpa.OfflineWhisperModelConfig(
          encoder: pick('encoder.int8.onnx'), decoder: pick('decoder.int8.onnx'), language: lang, task: 'transcribe'),
      tokens: pick('tokens.txt'),
      numThreads: 6,
      debug: false,
    ),
  ));
}

({String text, String lang}) run(sherpa.OfflineRecognizer r, Int16List pcm) {
  final f = Float32List(pcm.length);
  for (var i = 0; i < pcm.length; i++) {
    f[i] = pcm[i] / 32768.0;
  }
  final s = r.createStream();
  s.acceptWaveform(samples: f, sampleRate: 16000);
  r.decode(s);
  final res = r.getResult(s);
  s.free();
  return (text: res.text.trim(), lang: res.lang.replaceAll('<|', '').replaceAll('|>', ''));
}

Int16List load(String path, double scale) {
  final w = sherpa.readWave(path);
  return Int16List.fromList([for (final v in w.samples) (v * 32768 * scale).round().clamp(-32768, 32767)]);
}

Future<void> main(List<String> a) async {
  const lib = 'D:/live translation app/lt_app/build/windows/x64/runner/Release';
  DynamicLibrary.open('$lib/onnxruntime.dll');
  sherpa.initBindings(lib);
  final root = a[0];
  final scale = double.parse(a[3]);
  final multi = make('$root/whisper-small', '');
  final english = make('$root/whisper-distil-large-v3.5', 'en');

  final vi = load(a[1], scale), en = load(a[2], scale);
  final audio = <int>[...List.filled(16000, 0), ...vi, ...List.filled(24000, 0), ...en, ...List.filled(24000, 0)];
  final avg = vi.fold<double>(0, (s, v) => s + v * v) / vi.length;
  print('Vietnamese sentence level at this distance: RMS ~${avg.isNaN ? 0 : (avg).toStringAsFixed(0)} (squared mean)');

  final clock = Stopwatch()..start();
  final seg = Segmenter(clock, speechRms: 100, adaptive: true);
  final segments = <Segment>[];
  final pcm = Int16List.fromList(audio);
  for (var i = 0; i + 1600 <= pcm.length; i += 1600) {
    final s = seg.feed(Int16List.sublistView(pcm, i, i + 1600));
    if (s != null) segments.add(s);
    await Future<void>.delayed(const Duration(milliseconds: 1)); // lets the wall-clock based fallbacks tick
  }
  final tail = seg.flush();
  if (tail != null) segments.add(tail);
  print('segments found: ${segments.length}, peak levels: ${segments.map((s) => s.samples.fold<int>(0, (m, v) => v.abs() > m ? v.abs() : m)).toList()}');
  for (final s in segments) {
    final boosted = normalizeGain(s.samples);
    final heard = run(multi, boosted);
    var text = heard.text;
    if (heard.lang == 'en') text = run(english, boosted).text;
    final who = heard.lang == 'en' ? 'Đối tác (EN)' : (heard.lang == 'vi' ? 'Tôi (VI)' : 'bỏ qua (${heard.lang})');
    print('[$who] $text');
  }
}
