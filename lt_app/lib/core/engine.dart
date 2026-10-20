import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'audio_capture.dart';
import 'config.dart';
import 'model_manager.dart';
import 'segmenter.dart';
import 'services.dart';
import 'stt_worker.dart';

enum EngineState { idle, loading, running }

Future<Directory> recordsDir() async {
  final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/LiveTranslation');
  return dir..createSync(recursive: true);
}

/// capture -> segmenter -> Whisper -> translation. The recognised text is shown immediately and the
/// translation is filled in when it arrives, so slow translation never delays the next sentence.
class Engine extends ChangeNotifier {
  Engine(this.settings);
  final Settings settings;

  final lines = <Line>[];
  var state = EngineState.idle;
  var status = 'Sẵn sàng';
  String? lastSavedPath;

  /// Seconds spent recognising the most recent segment (shown so the user can judge model speed).
  double lastRecognitionSeconds = 0;

  final _capture = AudioCapture();
  final _clock = Stopwatch();
  final _segmenters = <String, Segmenter>{};
  final _workers = <String, SttWorker>{}; // model name -> worker
  final _modelOf = <String, String>{}; // source id -> model name
  final _chains = <String, Future<void>>{}; // per-source order
  Timer? _poll;

  double get elapsed => _clock.elapsedMilliseconds / 1000;

  void _set(String s) {
    status = s;
    notifyListeners();
  }

  Future<void> start({required bool lectureMode}) async {
    if (state != EngineState.idle) return;
    state = EngineState.loading;
    lines.clear();
    lastSavedPath = null;
    notifyListeners();
    try {
      final wanted = lectureMode ? {'sys'} : {'sys', 'mic'};
      _modelOf
        ..clear()
        ..['sys'] = settings.englishModel
        ..['mic'] = vietnameseModel;
      final threads = (Platform.numberOfProcessors ~/ 2).clamp(2, 8);
      for (final id in wanted) {
        final model = _modelOf[id]!;
        if (_workers.containsKey(model)) continue;
        final paths = await ModelManager.ensure(model, _set);
        _set('Đang nạp mô hình "$model"...');
        _workers[model] = await SttWorker.start(paths, threads: threads);
      }
      // free models that are no longer selected
      _workers.removeWhere((name, w) {
        final keep = wanted.any((id) => _modelOf[id] == name);
        if (!keep) w.dispose();
        return !keep;
      });

      _clock
        ..reset()
        ..start();
      _segmenters.clear();
      for (final id in wanted) {
        _segmenters[id] = Segmenter(_clock, speechRms: settings.speechRms);
      }
      final problems = await _capture.start(wanted, _onBlock);
      if (problems.length == wanted.length) {
        await _capture.stop();
        throw Exception(problems.join('\n'));
      }
      _poll = Timer.periodic(const Duration(milliseconds: 100), (_) {
        for (final e in _segmenters.entries) {
          final seg = e.value.pollTimeout();
          if (seg != null) _enqueue(e.key, seg);
        }
      });
      state = EngineState.running;
      _set(problems.isEmpty ? 'Đang nghe...' : problems.join(' | '));
    } catch (e) {
      state = EngineState.idle;
      _clock.stop();
      _set('Lỗi: $e');
    }
  }

  void _onBlock(String source, Int16List block) {
    final seg = _segmenters[source]?.feed(block);
    if (seg != null) _enqueue(source, seg);
  }

  /// Without headphones the microphone hears the speakers. A mic segment that overlaps loud system
  /// audio is that echo, not me speaking, so it is dropped instead of being mistranslated.
  bool _isEcho(String source, Segment seg) {
    if (source != 'mic' || settings.headphones) return false;
    final end = seg.start + seg.samples.length / sampleRate;
    return _segmenters['sys']?.wasLoudBetween(seg.start - 0.5, end + 0.5) ?? false;
  }

  void _enqueue(String source, Segment seg) {
    if (_isEcho(source, seg)) return;
    final prev = _chains[source] ?? Future.value();
    _chains[source] = prev.then((_) => _process(source, seg));
  }

  Future<void> _process(String source, Segment seg) async {
    final src = sources[source]!;
    try {
      final sw = Stopwatch()..start();
      final original = await _workers[_modelOf[source]]!.transcribe(src.whisperLang, seg.samples);
      lastRecognitionSeconds = sw.elapsedMilliseconds / 1000;
      if (original.isEmpty) return;
      final line = Line(seg.start, source, original);
      final at = lines.indexWhere((l) => l.seconds > line.seconds);
      lines.insert(at < 0 ? lines.length : at, line);
      notifyListeners();
      // translation runs on its own so the next segment can be recognised meanwhile
      unawaited(translate(original, src.from, src.to).then((t) {
        line.translated = t;
        notifyListeners();
      }).catchError((Object e) {
        line.translated = '(lỗi dịch)';
        notifyListeners();
      }));
    } catch (e) {
      _set('Lỗi nhận diện: $e');
    }
  }

  /// Stops capturing, lets pending segments finish, and saves the transcript as .txt.
  Future<void> stop() async {
    if (state != EngineState.running) return;
    _poll?.cancel();
    await _capture.stop();
    await Future.wait(_chains.values);
    _chains.clear();
    await Future<void>.delayed(const Duration(milliseconds: 800)); // let last translations land
    _clock.stop();
    state = EngineState.idle;
    if (lines.isEmpty) return _set('Đã dừng, không có nội dung để lưu');
    final dir = await recordsDir();
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final file = File('${dir.path}/meeting_${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}.txt');
    await file.writeAsString(transcriptText(lines));
    lastSavedPath = file.path;
    _set('Đã lưu bản ghi');
  }

  @override
  void dispose() {
    _poll?.cancel();
    for (final w in _workers.values) {
      w.dispose();
    }
    super.dispose();
  }
}
