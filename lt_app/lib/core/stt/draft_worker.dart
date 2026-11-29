import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../config/config.dart';

/// Files of a streaming transducer (zipformer) model.
class StreamingPaths {
  const StreamingPaths(this.encoder, this.decoder, this.joiner, this.tokens, {this.modelType = 'zipformer'});
  final String encoder, decoder, joiner, tokens;

  /// sherpa-onnx model family: the 20M model is 'zipformer', the larger accurate one 'zipformer2'.
  final String modelType;
}

/// Streaming recogniser that runs in its own isolate. It is fed audio continuously and reports the words
/// heard so far within ~100-200 ms, so the screen reacts while the person is still talking. Whisper (slow
/// but accurate) later replaces this draft with the final text.
class DraftWorker {
  DraftWorker._(this._send, this._isolate);
  final SendPort _send;
  final Isolate _isolate;
  final _finals = <int, Completer<String>>{};
  var _nextId = 0;

  /// Latest hypothesis for the utterance in progress (empty when idle).
  final partial = StreamController<String>.broadcast();

  static Future<DraftWorker> start(StreamingPaths paths, {int threads = 2}) async {
    final recv = ReceivePort();
    final isolate = await Isolate.spawn(_entry, [recv.sendPort, paths, threads]);
    final events = recv.asBroadcastStream();
    final send = await events.first as SendPort;
    final worker = DraftWorker._(send, isolate);
    events.listen((m) {
      final msg = m as List;
      if (msg[0] == 'partial') {
        worker.partial.add(msg[1] as String);
      } else if (msg[0] == 'final') {
        worker._finals.remove(msg[1] as int)?.complete(msg[2] as String);
      }
    });
    return worker;
  }

  /// Feeds 16 kHz mono audio. Cheap: the audio is only copied to the worker isolate.
  void feed(Int16List pcm) {
    final f = Float32List(pcm.length);
    for (var i = 0; i < pcm.length; i++) {
      f[i] = pcm[i] / 32768.0;
    }
    _send.send(['feed', TransferableTypedData.fromList([f])]);
  }

  /// Ends the current utterance: returns its full text and starts a fresh one.
  Future<String> finish() {
    final id = _nextId++;
    final c = Completer<String>();
    _finals[id] = c;
    _send.send(['finish', id]);
    return c.future.timeout(const Duration(seconds: 3), onTimeout: () {
      _finals.remove(id);
      return '';
    });
  }

  /// Drops the utterance in progress without reporting it.
  void reset() => _send.send(['reset']);

  void dispose() {
    _isolate.kill(priority: Isolate.immediate);
    partial.close();
  }

  /// The model outputs UPPER CASE without punctuation: make it readable (sentence case, "I").
  static String _prettify(String raw) {
    final t = raw.trim().toLowerCase();
    if (t.isEmpty) return '';
    final fixed = t.replaceAllMapped(RegExp(r"\bi('(?:m|ll|ve|d))?\b"), (m) => 'I${m[1] ?? ''}');
    return fixed[0].toUpperCase() + fixed.substring(1);
  }

  static void _entry(List args) {
    final out = args[0] as SendPort;
    final paths = args[1] as StreamingPaths;
    final threads = args[2] as int;
    final exeDir = File(Platform.resolvedExecutable).parent.path.replaceAll(r'\', '/');
    try {
      if (Platform.isWindows) {
        final ort = '$exeDir/onnxruntime.dll';
        if (File(ort).existsSync()) DynamicLibrary.open(ort);
        final api = '$exeDir/sherpa-onnx-c-api.dll';
        if (File(api).existsSync()) DynamicLibrary.open(api);
      }
    } catch (_) {}
    sherpa.initBindings(Platform.isWindows ? exeDir : null);

    final recognizer = sherpa.OnlineRecognizer(sherpa.OnlineRecognizerConfig(
      model: sherpa.OnlineModelConfig(
        transducer: sherpa.OnlineTransducerModelConfig(
          encoder: paths.encoder,
          decoder: paths.decoder,
          joiner: paths.joiner,
        ),
        tokens: paths.tokens,
        numThreads: threads,
        debug: false,
        modelType: paths.modelType,
      ),
      // endpointing is done by the app's own segmenter, so the recogniser never cuts by itself
      enableEndpoint: false,
    ));
    var stream = recognizer.createStream();
    var last = '';
    final inbox = ReceivePort();
    out.send(inbox.sendPort);

    String decodeReady() {
      while (recognizer.isReady(stream)) {
        recognizer.decode(stream);
      }
      return _prettify(recognizer.getResult(stream).text);
    }

    void restart() {
      stream.free();
      stream = recognizer.createStream();
      last = '';
    }

    inbox.listen((m) {
      final msg = m as List;
      try {
        switch (msg[0]) {
          case 'feed':
            final samples = (msg[1] as TransferableTypedData).materialize().asFloat32List();
            stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
            final text = decodeReady();
            if (text != last) {
              last = text;
              out.send(['partial', text]);
            }
          case 'finish':
            // trailing silence lets the model flush the last word
            stream.acceptWaveform(samples: Float32List(sampleRate ~/ 3), sampleRate: sampleRate);
            stream.inputFinished();
            final text = decodeReady();
            restart();
            out.send(['final', msg[1], text]);
            out.send(['partial', '']);
          case 'reset':
            restart();
            out.send(['partial', '']);
        }
      } catch (e) {
        if (msg[0] == 'finish') out.send(['final', msg[1], '']);
      }
    });
  }
}
