// ignore_for_file: avoid_print
// Dev check: offline transducer (Vietnamese zipformer) speed/accuracy on a wav, vs Whisper via stt_check.
// usage: dart run tool/vi_check.dart <model-dir> <wav> [threads]
import 'dart:ffi';
import 'dart:io';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

void main(List<String> a) {
  final dir = Directory(a[0]);
  String find(String prefix, String ext) => dir
      .listSync(recursive: true)
      .whereType<File>()
      .firstWhere((f) {
        final n = f.uri.pathSegments.last;
        return n.startsWith(prefix) && n.endsWith(ext) && !n.contains('test');
      })
      .path;
  const lib = 'D:/live translation app/lt_app/build/windows/x64/runner/Release';
  DynamicLibrary.open('$lib/onnxruntime.dll');
  sherpa.initBindings(lib);
  final r = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
    model: sherpa.OfflineModelConfig(
      transducer: sherpa.OfflineTransducerModelConfig(
          encoder: find('encoder', '.onnx'), decoder: find('decoder', '.onnx'), joiner: find('joiner', '.onnx')),
      tokens: find('tokens', '.txt'),
      numThreads: a.length > 2 ? int.parse(a[2]) : 4,
      modelType: 'transducer',
      debug: false,
    ),
  ));
  final wave = sherpa.readWave(a[1]);
  for (var i = 0; i < 2; i++) {
    final sw = Stopwatch()..start();
    final s = r.createStream();
    s.acceptWaveform(samples: wave.samples, sampleRate: wave.sampleRate);
    r.decode(s);
    final t = r.getResult(s).text;
    print('(${sw.elapsedMilliseconds} ms for ${(wave.samples.length / wave.sampleRate).toStringAsFixed(1)} s audio) $t');
    s.free();
  }
}
