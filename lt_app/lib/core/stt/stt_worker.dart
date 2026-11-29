import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../config/config.dart';

class ModelPaths {
  const ModelPaths(this.encoder, this.decoder, this.tokens, {this.joiner = ''});
  final String encoder, decoder, tokens;

  /// Set for an offline transducer (the fast Vietnamese zipformer); empty means a Whisper model.
  final String joiner;
}

// Phrases Whisper tends to invent on near-silence
const _hallucinations = {'thank you.', 'thanks for watching.', 'thanks for watching!', 'you', 'bye.'};

/// Recognised text and the language Whisper reported ("en", "vi", ...; relevant when auto-detecting).
typedef SttResult = ({String text, String lang});

/// Runs Whisper (sherpa-onnx) in a background isolate so the UI never freezes.
class SttWorker {
  SttWorker._(this._send, this._isolate);
  final SendPort _send;
  final Isolate _isolate;
  final _pending = <int, Completer<SttResult>>{};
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
        c?.complete((text: msg[1] as String, lang: _cleanLang(msg[3] as String? ?? '')));
      }
    });
    return worker;
  }

  /// Whisper may report the language as "en" or "<|en|>".
  static String _cleanLang(String l) => l.replaceAll('<|', '').replaceAll('|>', '').trim();

  /// [language] "" = let Whisper detect it (the result's lang says what it heard).
  /// [prompt] optional text prompt to steer Whisper towards specific languages/context.
  Future<SttResult> transcribe(
    String language,
    Int16List pcm, {
    String prompt = '',
  }) {
    final id = _nextId++;
    final c = Completer<SttResult>();
    _pending[id] = c;
    final f = Float32List(pcm.length);
    for (var i = 0; i < pcm.length; i++) {
      f[i] = pcm[i] / 32768.0;
    }
    _send.send([id, language, TransferableTypedData.fromList([f]), prompt]);
    // if the isolate ever dies, fail instead of hanging the whole pipeline (and the Stop button)
    return c.future.timeout(const Duration(seconds: 90), onTimeout: () {
      _pending.remove(id);
      throw TimeoutException('Nhận diện quá lâu (>90 giây)');
    });
  }

  void dispose() => _isolate.kill(priority: Isolate.immediate);

  /// The transducer outputs UPPER CASE without punctuation: sentence case reads better and translates better.
  static String _prettify(String raw) {
    final t = raw.trim().toLowerCase();
    return t.isEmpty ? '' : t[0].toUpperCase() + t.substring(1);
  }

  static void _entry(List args) {
    final out = args[0] as SendPort;
    final paths = args[1] as ModelPaths;
    final threads = args[2] as int;

    final exeDir = File(Platform.resolvedExecutable).parent.path.replaceAll(r'\', '/');
    try {
      if (Platform.isWindows) {
        final ortPath = '$exeDir/onnxruntime.dll';
        if (File(ortPath).existsSync()) {
          DynamicLibrary.open(ortPath);
        }
        final sherpaPath = '$exeDir/sherpa-onnx-c-api.dll';
        if (File(sherpaPath).existsSync()) {
          DynamicLibrary.open(sherpaPath);
        }
      }
    } catch (_) {}
    sherpa.initBindings(Platform.isWindows ? exeDir : null);

    final recognizers = <String, sherpa.OfflineRecognizer>{};
    final inbox = ReceivePort();
    out.send(inbox.sendPort);

    sherpa.OfflineRecognizer recognizerFor(String lang) =>
        recognizers.putIfAbsent(lang, () {
          if (paths.joiner.isNotEmpty) {
            return sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
              model: sherpa.OfflineModelConfig(
                transducer: sherpa.OfflineTransducerModelConfig(
                    encoder: paths.encoder, decoder: paths.decoder, joiner: paths.joiner),
                tokens: paths.tokens,
                numThreads: threads,
                modelType: 'transducer',
                debug: false,
              ),
            ));
          }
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
        final lang = msg[1] as String;
        final samples = (msg[2] as TransferableTypedData).materialize().asFloat32List();
        final prompt = msg.length > 3 ? (msg[3] as String? ?? '') : '';

        final r = recognizerFor(lang);
        final stream = r.createStream();
        if (prompt.isNotEmpty) {
          try {
            stream.setOption(key: 'prompt', value: prompt);
            stream.setOption(key: 'initial_prompt', value: prompt);
          } catch (_) {}
        }
        stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
        r.decode(stream);
        final result = r.getResult(stream);
        var text = result.text.trim();
        if (paths.joiner.isNotEmpty) text = _prettify(text);
        stream.free();
        out.send([id, _hallucinations.contains(text.toLowerCase()) ? '' : text, null, result.lang]);
      } catch (e) {
        out.send([id, '', e.toString(), '']);
      }
    });
  }
}
