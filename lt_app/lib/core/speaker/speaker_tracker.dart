import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../config/config.dart';

/// Online speaker clustering. Every sentence gives one voice embedding; it joins the closest known speaker
/// (cosine similarity) or starts a new one. No enrolment: "Người 1", "Người 2"... appear as people talk.
///
/// Pure Dart (no native code) so it can be unit tested.
class SpeakerTracker {
  SpeakerTracker({this.threshold = 0.55, this.maxSpeakers = 6, this.minReliableSeconds = 1.0});

  /// Cosine similarity needed to say "same person" (measured: same voice ~0.85, different ~0.45).
  final double threshold;
  final int maxSpeakers;

  /// Sentences shorter than this give unreliable embeddings: they only join an existing speaker.
  final double minReliableSeconds;

  final _centroids = <List<double>>[];
  final _weights = <double>[];
  var _last = 0;

  int get count => _centroids.length;

  /// Returns the speaker number (1-based) for a sentence of [seconds] length with this [embedding].
  int assign(List<double> embedding, double seconds) {
    final e = _normalize(embedding);
    var best = -1;
    var bestSim = -1.0;
    for (var i = 0; i < _centroids.length; i++) {
      final s = _dot(e, _centroids[i]);
      if (s > bestSim) {
        bestSim = s;
        best = i;
      }
    }
    final reliable = seconds >= minReliableSeconds;
    if (best >= 0 && bestSim >= threshold) {
      if (reliable) _merge(best, e, seconds);
      return _last = best + 1;
    }
    if (!reliable) {
      // too short to start a new person: keep the previous speaker (a short "yes", "okay"...)
      return _centroids.isEmpty ? _start(e, seconds) : (_last == 0 ? 1 : _last);
    }
    if (_centroids.length >= maxSpeakers) return _last = best + 1;
    return _start(e, seconds);
  }

  int _start(List<double> e, double seconds) {
    _centroids.add(List.of(e));
    _weights.add(seconds);
    return _last = _centroids.length;
  }

  void _merge(int i, List<double> e, double seconds) {
    final w = _weights[i];
    final c = _centroids[i];
    for (var k = 0; k < c.length; k++) {
      c[k] = (c[k] * w + e[k] * seconds) / (w + seconds);
    }
    _centroids[i] = _normalize(c);
    _weights[i] = w + seconds;
  }

  void reset() {
    _centroids.clear();
    _weights.clear();
    _last = 0;
  }

  static List<double> _normalize(List<double> v) {
    var n = 0.0;
    for (final x in v) {
      n += x * x;
    }
    n = sqrt(n);
    return n == 0 ? List.of(v) : [for (final x in v) x / n];
  }

  static double _dot(List<double> a, List<double> b) {
    var s = 0.0;
    for (var i = 0; i < a.length; i++) {
      s += a[i] * b[i];
    }
    return s;
  }
}

/// Computes voice embeddings in a background isolate (about 50-150 ms per sentence).
class SpeakerEmbedder {
  SpeakerEmbedder._(this._send, this._isolate);
  final SendPort _send;
  final Isolate _isolate;
  final _pending = <int, Completer<List<double>?>>{};
  var _nextId = 0;

  static Future<SpeakerEmbedder> start(String modelPath, {int threads = 1}) async {
    final recv = ReceivePort();
    final isolate = await Isolate.spawn(_entry, [recv.sendPort, modelPath, threads]);
    final events = recv.asBroadcastStream();
    final first = await events.first;
    if (first is String) {
      isolate.kill();
      throw Exception(first);
    }
    final w = SpeakerEmbedder._(first as SendPort, isolate);
    events.listen((m) {
      final msg = m as List;
      w._pending.remove(msg[0] as int)?.complete(msg[1] as List<double>?);
    });
    return w;
  }

  /// Null when the audio is too short or the model fails: the caller then just has no speaker label.
  Future<List<double>?> embed(Int16List pcm) {
    final id = _nextId++;
    final c = Completer<List<double>?>();
    _pending[id] = c;
    final f = Float32List(pcm.length);
    for (var i = 0; i < pcm.length; i++) {
      f[i] = pcm[i] / 32768.0;
    }
    _send.send([id, TransferableTypedData.fromList([f])]);
    return c.future.timeout(const Duration(seconds: 8), onTimeout: () {
      _pending.remove(id);
      return null;
    });
  }

  void dispose() => _isolate.kill(priority: Isolate.immediate);

  static void _entry(List args) {
    final out = args[0] as SendPort;
    final modelPath = args[1] as String;
    final threads = args[2] as int;
    sherpa.SpeakerEmbeddingExtractor extractor;
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path.replaceAll(r'\', '/');
      if (Platform.isWindows) {
        final ort = '$exeDir/onnxruntime.dll';
        if (File(ort).existsSync()) DynamicLibrary.open(ort);
        final api = '$exeDir/sherpa-onnx-c-api.dll';
        if (File(api).existsSync()) DynamicLibrary.open(api);
      }
      sherpa.initBindings(Platform.isWindows ? exeDir : null);
      extractor = sherpa.SpeakerEmbeddingExtractor(
        config: sherpa.SpeakerEmbeddingExtractorConfig(model: modelPath, numThreads: threads, debug: false),
      );
    } catch (e) {
      out.send('Không nạp được mô hình người nói: $e');
      return;
    }
    final inbox = ReceivePort();
    out.send(inbox.sendPort);
    inbox.listen((m) {
      final msg = m as List;
      final id = msg[0] as int;
      try {
        final samples = (msg[1] as TransferableTypedData).materialize().asFloat32List();
        if (samples.length < sampleRate * 0.5) return out.send([id, null]);
        final stream = extractor.createStream();
        stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
        stream.inputFinished();
        if (!extractor.isReady(stream)) {
          stream.free();
          return out.send([id, null]);
        }
        final emb = extractor.compute(stream);
        stream.free();
        out.send([id, emb.map((x) => x.toDouble()).toList()]);
      } catch (_) {
        out.send([id, null]);
      }
    });
  }
}
