// ignore_for_file: avoid_print
// Dev check: streaming recogniser (live draft) on a wav file, chunk by chunk like the app does.
// usage: dart run tool/draft_check.dart <model-dir> <wav>
import 'dart:ffi';
import 'dart:io';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

void main(List<String> a) {
  final dir = Directory(a[0]);
  String find(String prefix, {String ext = '.onnx'}) {
    final fs = dir.listSync(recursive: true).whereType<File>().where((f) {
      final n = f.uri.pathSegments.last;
      return n.startsWith(prefix) && n.endsWith(ext);
    }).toList();
    return fs.firstWhere((f) => f.path.contains('.int8.'), orElse: () => fs.first).path;
  }

  const lib = 'D:/live translation app/lt_app/build/windows/x64/runner/Release';
  DynamicLibrary.open('$lib/onnxruntime.dll');
  sherpa.initBindings(lib);
  final r = sherpa.OnlineRecognizer(sherpa.OnlineRecognizerConfig(
    model: sherpa.OnlineModelConfig(
      transducer: sherpa.OnlineTransducerModelConfig(
          encoder: find('encoder'), decoder: find('decoder'), joiner: find('joiner')),
      tokens: find('tokens', ext: '.txt'),
      numThreads: 2,
      debug: false,
      modelType: a.length > 2 ? a[2] : 'zipformer',
    ),
    enableEndpoint: false,
  ));
  final wave = sherpa.readWave(a[1]);
  final s = r.createStream();
  final sw = Stopwatch()..start();
  final chunk = wave.sampleRate ~/ 10; // 100 ms like the app's capture blocks
  var last = '';
  for (var i = 0; i < wave.samples.length; i += chunk) {
    final end = (i + chunk).clamp(0, wave.samples.length);
    s.acceptWaveform(samples: wave.samples.sublist(i, end), sampleRate: wave.sampleRate);
    while (r.isReady(s)) {
      r.decode(s);
    }
    final t = r.getResult(s).text;
    if (t != last) {
      last = t;
      print('[${(i / wave.sampleRate).toStringAsFixed(1)}s audio, ${sw.elapsedMilliseconds} ms cpu] $t');
    }
  }
  print('audio ${(wave.samples.length / wave.sampleRate).toStringAsFixed(1)} s, total decode ${sw.elapsedMilliseconds} ms');
}
