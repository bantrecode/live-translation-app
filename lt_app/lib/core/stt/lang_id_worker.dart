import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../config/config.dart';
import 'stt_worker.dart';

/// Spoken-language identification (Whisper tiny, ~100-350 ms) in a background isolate. Used by face-to-face
/// mode to decide whether a sentence is English or Vietnamese. Whisper tiny is reliable for English but often
/// calls Vietnamese "zh"/"th", so callers only ask "is it English?".
class LangIdWorker {
  LangIdWorker._(this._send, this._isolate);
  final SendPort _send;
  final Isolate _isolate;
  final _pending = <int, Completer<String>>{};
  var _nextId = 0;

  static Future<LangIdWorker> start(ModelPaths paths, {int threads = 2}) async {
    final recv = ReceivePort();
    final isolate = await Isolate.spawn(_entry, [recv.sendPort, paths, threads]);
    final events = recv.asBroadcastStream();
    final first = await events.first;
    if (first is String) {
      isolate.kill();
      throw Exception(first);
    }
    final w = LangIdWorker._(first as SendPort, isolate);
    events.listen((m) {
      final msg = m as List;
      w._pending.remove(msg[0] as int)?.complete(msg[1] as String);
    });
    return w;
  }

  /// Language code ("en", "vi", "zh"...), or "" if unknown.
  Future<String> detect(Int16List pcm) {
    final id = _nextId++;
    final c = Completer<String>();
    _pending[id] = c;
    final f = Float32List(pcm.length);
    for (var i = 0; i < pcm.length; i++) {
      f[i] = pcm[i] / 32768.0;
    }
    _send.send([id, TransferableTypedData.fromList([f])]);
    return c.future.timeout(const Duration(seconds: 5), onTimeout: () {
      _pending.remove(id);
      return '';
    });
  }

  void dispose() => _isolate.kill(priority: Isolate.immediate);

  static void _entry(List args) {
    final out = args[0] as SendPort;
    final paths = args[1] as ModelPaths;
    final threads = args[2] as int;
    sherpa.SpokenLanguageIdentification lid;
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path.replaceAll(r'\', '/');
      if (Platform.isWindows) {
        final ort = '$exeDir/onnxruntime.dll';
        if (File(ort).existsSync()) DynamicLibrary.open(ort);
        final api = '$exeDir/sherpa-onnx-c-api.dll';
        if (File(api).existsSync()) DynamicLibrary.open(api);
      }
      sherpa.initBindings(Platform.isWindows ? exeDir : null);
      lid = sherpa.SpokenLanguageIdentification(sherpa.SpokenLanguageIdentificationConfig(
        whisper: sherpa.SpokenLanguageIdentificationWhisperConfig(encoder: paths.encoder, decoder: paths.decoder),
        numThreads: threads,
      ));
    } catch (e) {
      out.send('Không nạp được bộ nhận diện ngôn ngữ: $e');
      return;
    }
    final inbox = ReceivePort();
    out.send(inbox.sendPort);
    inbox.listen((m) {
      final msg = m as List;
      final id = msg[0] as int;
      try {
        final samples = (msg[1] as TransferableTypedData).materialize().asFloat32List();
        final s = lid.createStream();
        s.acceptWaveform(samples: samples, sampleRate: sampleRate);
        final r = lid.compute(s);
        s.free();
        out.send([id, r.lang]);
      } catch (_) {
        out.send([id, '']);
      }
    });
  }
}
