// ignore_for_file: avoid_print
// Dev check: cosine similarity of voice embeddings (same speaker halves vs different speakers).
// usage: dart run tool/speaker_check.dart <model.onnx> <a.wav> <b.wav>
import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

void main(List<String> a) {
  const lib = 'D:/live translation app/lt_app/build/windows/x64/runner/Release';
  DynamicLibrary.open('$lib/onnxruntime.dll');
  sherpa.initBindings(lib);
  final ex = sherpa.SpeakerEmbeddingExtractor(
      config: sherpa.SpeakerEmbeddingExtractorConfig(model: a[0], numThreads: 1, debug: false));
  Float32List emb(Float32List s, int rate) {
    final st = ex.createStream();
    st.acceptWaveform(samples: s, sampleRate: rate);
    st.inputFinished();
    final e = ex.compute(st);
    st.free();
    return e;
  }

  double cos(Float32List x, Float32List y) {
    var d = 0.0, nx = 0.0, ny = 0.0;
    for (var i = 0; i < x.length; i++) {
      d += x[i] * y[i];
      nx += x[i] * x[i];
      ny += y[i] * y[i];
    }
    return d / sqrt(nx * ny);
  }

  final w1 = sherpa.readWave(a[1]), w2 = sherpa.readWave(a[2]);
  final sw = Stopwatch()..start();
  final h = w1.samples.length ~/ 2;
  final e1a = emb(Float32List.sublistView(w1.samples, 0, h), w1.sampleRate);
  print('embedding of ${(h / w1.sampleRate).toStringAsFixed(1)} s took ${sw.elapsedMilliseconds} ms (dim ${e1a.length})');
  final e1b = emb(Float32List.sublistView(w1.samples, h), w1.sampleRate);
  final e2 = emb(w2.samples, w2.sampleRate);
  print('same speaker (two halves of a): ${cos(e1a, e1b).toStringAsFixed(3)}');
  print('different speakers (a vs b):    ${cos(e1a, e2).toStringAsFixed(3)}');
}
