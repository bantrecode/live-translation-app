// ignore_for_file: avoid_print
// Dev check: recognise a wav file with the downloaded Whisper model (no UI needed).
// usage: dart run tool/stt_check.dart <model-dir> <wav> <lang>
import 'dart:ffi';
import 'dart:io';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

void main(List<String> a) {
  final dir = Directory(a[0]);
  String find(String suffix) =>
      dir.listSync(recursive: true).whereType<File>().firstWhere((f) => f.path.endsWith(suffix)).path;
  // Windows ships an older onnxruntime.dll in System32; preload the matching one by full path.
  const lib = 'D:/live translation app/lt_app/build/windows/x64/runner/Release';
  DynamicLibrary.open('$lib/onnxruntime.dll');
  sherpa.initBindings(lib);
  final enc = dir.listSync(recursive: true).whereType<File>().any((f) => f.path.endsWith('encoder.int8.onnx'))
      ? find('encoder.int8.onnx')
      : find('encoder.onnx');
  final dec = dir.listSync(recursive: true).whereType<File>().any((f) => f.path.endsWith('decoder.int8.onnx'))
      ? find('decoder.int8.onnx')
      : find('decoder.onnx');
  final r = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
    model: sherpa.OfflineModelConfig(
      whisper: sherpa.OfflineWhisperModelConfig(encoder: enc, decoder: dec, language: a[2], task: 'transcribe'),
      tokens: find('tokens.txt'),
      numThreads: 6,
      debug: false,
    ),
  ));
  final wave = sherpa.readWave(a[1]);
  final sw = Stopwatch()..start();
  final s = r.createStream();
  s.acceptWaveform(samples: wave.samples, sampleRate: wave.sampleRate);
  r.decode(s);
  final res = r.getResult(s);
  print('(${sw.elapsedMilliseconds} ms) lang=${res.lang} text=${res.text}');
  s.free();
  r.free();
}
