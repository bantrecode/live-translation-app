import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'config.dart';

class ModelPaths {
  const ModelPaths(this.encoder, this.decoder, this.tokens);
  final String encoder, decoder, tokens;
}

// Phrases Whisper tends to invent on near-silence
const _hallucinations = {'thank you.', 'thanks for watching.', 'thanks for watching!', 'you', 'bye.'};

/// Runs Whisper (sherpa-onnx) in a background isolate so the UI never freezes.
class SttWorker {
  SttWorker._(this._send, this._isolate);
  final SendPort _send;
  final Isolate _isolate;
  final _pending = <int, Completer<String>>{};
  var _nextId = 0;

  static Future<SttWorker> start(ModelPaths paths, {int threads = 4}) async {
    final recv = ReceivePort();
    final isolate = await Isolate.spawn(_entry, [recv.sendPort, paths, threads]);
    final events = recv.asBroadcastStream();
    final send = await events.first as SendPort;
    final worker = SttWorker._(send, isolate);
    events.listen((m) {
      final msg = m as List;
      final c = worker._pending.remove(msg[0] as int);
      if (msg[2] != null) {
        c?.completeError(msg[2] as String);
      } else {
        c?.complete(msg[1] as String);
      }
    });
    return worker;
  }

  Future<String> transcribe(String language, Int16List pcm) {
    final id = _nextId++;
    final c = Completer<String>();
    _pending[id] = c;
    final f = Float32List(pcm.length);
    for (var i = 0; i < pcm.length; i++) {
      f[i] = pcm[i] / 32768.0;
    }
    _send.send([id, language, TransferableTypedData.fromList([f])]);
    // if the isolate ever dies, fail instead of hanging the whole pipeline (and the Stop button)
    return c.future.timeout(const Duration(seconds: 90), onTimeout: () {
      _pending.remove(id);
      throw TimeoutException('Nhận diện quá lâu (>90 giây)');
    });
  }

  void dispose() => _isolate.kill(priority: Isolate.immediate);

  static void _entry(List args) {
    final out = args[0] as SendPort;
    final paths = args[1] as ModelPaths;
    final threads = args[2] as int;
    sherpa.initBindings();
    final recognizers = <String, sherpa.OfflineRecognizer>{};
    final inbox = ReceivePort();
    out.send(inbox.sendPort);

    sherpa.OfflineRecognizer recognizerFor(String lang) =>
        recognizers.putIfAbsent(lang, () {
          return sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
            model: sherpa.OfflineModelConfig(
              whisper: sherpa.OfflineWhisperModelConfig(
                encoder: paths.encoder,
                decoder: paths.decoder,
                language: lang,
                task: 'transcribe',
              ),
              tokens: paths.tokens,
              numThreads: threads,
              debug: false,
            ),
          ));
        });

    inbox.listen((m) {
      final msg = m as List;
      final id = msg[0] as int;
      try {
        final samples = (msg[2] as TransferableTypedData).materialize().asFloat32List();
        final r = recognizerFor(msg[1] as String);
        final stream = r.createStream();
        stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
        r.decode(stream);
        final text = r.getResult(stream).text.trim();
        stream.free();
        out.send([id, _hallucinations.contains(text.toLowerCase()) ? '' : text, null]);
      } catch (e) {
        out.send([id, '', e.toString()]);
      }
    });
  }
}
