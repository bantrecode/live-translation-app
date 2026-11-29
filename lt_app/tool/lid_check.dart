// ignore_for_file: avoid_print
// Dev check: spoken language identification (Whisper tiny) speed and result on wav files.
// usage: dart run tool/lid_check.dart <whisper-tiny-dir> <wav>...
import 'dart:ffi';
import 'dart:io';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

void main(List<String> a) {
  final dir = Directory(a[0]);
  String find(String suffix) => dir.listSync(recursive: true).whereType<File>().firstWhere((f) => f.path.endsWith(suffix)).path;
  const lib = 'D:/live translation app/lt_app/build/windows/x64/runner/Release';
  DynamicLibrary.open('$lib/onnxruntime.dll');
  sherpa.initBindings(lib);
  final lid = sherpa.SpokenLanguageIdentification(sherpa.SpokenLanguageIdentificationConfig(
    whisper: sherpa.SpokenLanguageIdentificationWhisperConfig(
        encoder: find('tiny-encoder.int8.onnx'), decoder: find('tiny-decoder.int8.onnx')),
    numThreads: 2,
  ));
  for (final f in a.skip(1)) {
    final w = sherpa.readWave(f);
    for (var i = 0; i < 2; i++) {
      final sw = Stopwatch()..start();
      final s = lid.createStream();
      s.acceptWaveform(samples: w.samples, sampleRate: w.sampleRate);
      final r = lid.compute(s);
      s.free();
      if (i == 1) print('${f.split('/').last}: lang=${r.lang} in ${sw.elapsedMilliseconds} ms');
    }
  }
}
