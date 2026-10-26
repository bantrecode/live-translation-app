import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'audio_capture.dart';
import 'config.dart';
import 'local_ai.dart';
import 'ai_router.dart';
import 'gemini.dart';
import 'model_manager.dart';
import 'network_status.dart';
import 'segmenter.dart';
import 'services.dart';
import 'stt_worker.dart';
import 'translate_router.dart';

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

  /// Offline toolkit (envit5 translator, local LLM); created in [init].
  late final LocalAi localAi;
  late final TranslateRouter router;

  /// Whether this device can reach the internet; online engines are used only while it can.
  final network = NetworkStatus();

  /// Must be called once before the first use (finds the bundled/downloaded offline models).
  Future<void> init() async {
    localAi = LocalAi(await modelRoots(), settings: settings);
    router = TranslateRouter(localAi, translate,
        isOnline: () => network.online.value, onOnlineFailure: network.reportFailure);
    unawaited(network.start());
    if (Platform.isAndroid) {
      unawaited(router.mobile.ensureModel('en', 'vi'));
      unawaited(router.mobile.ensureModel('vi', 'en'));
    }
  }

  /// Engine that produced the latest translation: 'online' (Google) or 'local' (envit5).
  String get translateEngine => router.lastEngine;

  final lines = <Line>[];
  var state = EngineState.idle;
  var status = 'Sẵn sàng';
  String? lastSavedPath;
  var paused = false;
  var mode = Mode.study;

  /// Shown when the microphone is on but delivers (almost) no signal, with what to check.
  var micWarning = '';
  final _peak = <String, double>{};
  var _micChecked = false;

  /// Input level 0..1 per source, for the meters (separate notifiers so only the meters repaint).
  final levels = {'sys': ValueNotifier<double>(0), 'mic': ValueNotifier<double>(0)};

  /// Seconds spent recognising the most recent segment (shown so the user can judge model speed).
  double lastRecognitionSeconds = 0;

  final _capture = AudioCapture();
  final _clock = Stopwatch();
  final _segmenters = <String, Segmenter>{};
  final _workers = <String, SttWorker>{}; // stream id ('sys', 'mic') -> dedicated worker isolate
  final _activeWorkerModel = <String, String>{}; // stream id -> model name loaded
  final _chains = <String, Future<void>>{}; // per-source order
  Timer? _poll;
  Timer? _autosave;
  String? _sessionPath;
  var _pendingTranslations = 0;
  Timer? _refineTimer;
  var _refining = false;

  /// Short note about the background Gemini refinement (shown under the transcript).
  var refineNote = '';
  double? downloadProgress;

  double get elapsed => _clock.elapsedMilliseconds / 1000;

  /// Thêm một câu nhận diện được từ ô chat màn hình (OCR) vào luồng dịch chính
  void addChatLine(String original, String translated) {
    final line = Line(elapsed, 'chat', original);
    line.translated = translated;
    lines.add(line);
    notifyListeners();
  }

  void _set(String s, [double? progress]) {
    status = s;
    downloadProgress = progress;
    notifyListeners();
  }

  static bool _hasVietnameseDiacritics(String text) {
    return RegExp(
      r'[àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ]',
      caseSensitive: false,
    ).hasMatch(text);
  }

  /// Checks whether an incoming segment should be stitched into the previous line
  /// (e.g. speaker took a brief pause/breath in the middle of a sentence).
  bool _shouldMergeWithPrevious(Line prev, String sourceId, double segStart, String newText) {
    if (prev.source != sourceId) return false;
    final timeGap = segStart - prev.seconds;
    if (timeGap > 3.5 || timeGap < 0) return false;

    final prevText = prev.original.trim();
    if (prevText.isEmpty) return false;
    if (prevText.length > 250) return false;

    final endsWithTerminal = RegExp(r'[\.\?\!…]$').hasMatch(prevText);
    final endsWithConnector = RegExp(
      r'\b(and|or|but|to|that|in|on|at|for|with|of|is|are|was|were|so|because|if|as|với|và|hoặc|nhưng|để|cho|trong|tại|vì|là|thì|mà|của|về|nếu|khi|rằng)\s*$',
      caseSensitive: false,
    ).hasMatch(prevText);

    final trimmedNew = newText.trim();
    final startsWithLowercase = trimmedNew.isNotEmpty &&
        trimmedNew[0].toLowerCase() == trimmedNew[0] &&
        !RegExp(r'^[A-ZÀ-Ỹ0-9]').hasMatch(trimmedNew);

    final startsWithConnector = RegExp(
      r'^(and|or|but|to|that|with|in|on|at|for|because|với|và|hoặc|nhưng|để|cho|trong|tại|vì|là|thì|mà|của|về|nếu|rằng)\b',
      caseSensitive: false,
    ).hasMatch(trimmedNew);

    if (endsWithConnector || startsWithConnector) return true;
    if (!endsWithTerminal && (startsWithLowercase || timeGap <= 2.2)) return true;

    return false;
  }

  Future<void> start({required Mode mode}) async {
    if (state != EngineState.idle) return;
    state = EngineState.loading;
    lines.clear();
    lastSavedPath = null;
    paused = false;
    refineNote = '';
    micWarning = '';
    _peak.clear();
    _micChecked = false;
    this.mode = mode;
    notifyListeners();
    try {
      final isDesktop = Platform.isWindows;
      final wanted = switch (mode) {
        Mode.study => isDesktop ? {'sys'} : {'mic'},
        Mode.meeting => isDesktop ? {'sys', 'mic'} : {'mic'},
        Mode.faceToFace => {'mic'},
      };

      final threads = (Platform.numberOfProcessors - 1).clamp(4, 8);

      // Clean up workers no longer needed
      _workers.removeWhere((id, w) {
        final keep = wanted.contains(id);
        if (!keep) {
          w.dispose();
          _activeWorkerModel.remove(id);
        }
        return !keep;
      });

      // Spawn separate dedicated worker isolates for each stream
      for (final id in wanted) {
        final model = (id == 'sys' || (mode == Mode.study && !isDesktop))
            ? settings.englishModel
            : settings.vietnameseModel;
        if (_workers.containsKey(id) && _activeWorkerModel[id] == model) {
          continue; // reuse existing worker isolate if model matches
        }
        _workers[id]?.dispose();
        _workers.remove(id);

        final label = id == 'sys'
            ? 'Loa ($model)'
            : (mode == Mode.study ? 'Micro bài giảng ($model)' : 'Micro ($model)');
        _set('Đang nạp mô hình cho $label...');
        final paths = await ModelManager.ensure(model, _set);
        _workers[id] = await SttWorker.start(paths, threads: threads);
        _activeWorkerModel[id] = model;
      }

      _clock
        ..reset()
        ..start();
      final fast = settings.fastResponse;
      _segmenters.clear();
      for (final id in wanted) {
        if (mode == Mode.faceToFace) {
          // Chế độ Gặp mặt: 1 mic giữa 2 người, hội thoại trực tiếp liên tục.
          _segmenters[id] = Segmenter(
            _clock,
            speechRms: settings.micRms,
            adaptive: true,
            endSilenceSec: fast ? 0.65 : 0.85, // Giữ đủ nhịp thở tiếng Việt, không cắt cụt giữa chừng
            minSpeechSec: 0.25,
            maxSegmentSec: 12.0,
          );
        } else if (mode == Mode.meeting) {
          // Chế độ Họp Online: Kênh Loa và Mic hoàn toàn độc lập
          _segmenters[id] = id == 'mic'
              ? Segmenter(
                  _clock,
                  speechRms: settings.micRms,
                  adaptive: true,
                  endSilenceSec: fast ? 0.65 : 0.85, // Cho câu tiếng Việt đủ thời gian lấy hơi
                  minSpeechSec: 0.25,
                  maxSegmentSec: 10.0,
                )
              : Segmenter(
                  _clock,
                  speechRms: settings.speechRms,
                  adaptive: false,
                  endSilenceSec: fast ? 0.45 : 0.8, // 450ms Loa ngắt là dịch liền tức thì
                  minSpeechSec: 0.25,
                  maxSegmentSec: 10.0,
                );
        } else {
          // Chế độ Học (chỉ Loa sys trên Desktop, hoặc Micro bài giảng trên Mobile)
          _segmenters[id] = Segmenter(
            _clock,
            speechRms: isDesktop ? settings.speechRms : settings.micRms,
            adaptive: !isDesktop,
            endSilenceSec: fast ? 0.45 : 0.8,
            minSpeechSec: fast ? 0.25 : 0.35,
            maxSegmentSec: 10.0,
          );
        }
      }

      final problems = await _capture.start(wanted, _onBlock, micId: settings.micDevice, speakerId: settings.speakerDevice);
      if (problems.length == wanted.length) {
        await _capture.stop();
        throw Exception(problems.join('\n'));
      }
      _poll = Timer.periodic(const Duration(milliseconds: 40), (_) {
        _checkMicSignal();
        if (paused) return;
        for (final e in _segmenters.entries) {
          final seg = e.value.pollTimeout();
          if (seg != null) _enqueue(e.key, seg);
        }
      });
      final dir = await recordsDir();
      final t = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      _sessionPath = '${dir.path}/meeting_${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}.txt';
      // draft every 30 s so a crash or power loss does not lose the meeting
      _autosave = Timer.periodic(const Duration(seconds: 30), (_) => _saveDraft());
      if (settings.refine && settings.geminiKey.isNotEmpty && !settings.offlineMode) { // each batch re-checks the network
        _refineTimer = Timer.periodic(const Duration(seconds: 45), (_) => _refineBatch(lines));
      }
      state = EngineState.running;
      _set(problems.isEmpty ? 'Đang nghe...' : problems.join(' | '));
    } catch (e) {
      // release anything opened before the failure so the next attempt starts clean
      _poll?.cancel();
      _autosave?.cancel();
      _refineTimer?.cancel();
      await _capture.stop();
      state = EngineState.idle;
      _clock.stop();
      _set('Lỗi: $e');
    }
  }

  /// Sends not-yet-refined English lines (older than 20 s, unless [everything]) to Gemini, which corrects
  /// recognition errors using context and returns a clearer Vietnamese translation. Slow, so it runs in
  /// the background; failures never affect live translation. Online first: if Gemini fails (quota,
  /// no internet) and [allowLocal] is set, the local model does the job. Returns the lines improved.
  Future<int> _refineBatch(List<Line> pool, {bool everything = false, bool allowLocal = false}) async {
    final online = settings.geminiKey.isNotEmpty && !settings.offlineMode && network.online.value;
    final local = allowLocal && localAi.llm.available;
    if (_refining || !settings.refine || (!online && !local)) return 0;
    final cutoff = elapsed - 20;
    final batch = pool
        .where((l) =>
            !l.refined &&
            l.translated != null &&
            l.translated != '(lỗi dịch)' &&
            (everything || l.seconds < cutoff))
        .take(online ? 15 : 6) // the local model is slower, so it gets smaller batches
        .toList();
    if (batch.isEmpty) return 0;
    _refining = true;
    try {
      final items = [
        for (var i = 0; i < batch.length; i++)
          RefineItem(i, batch[i].original, batch[i].translated!, source: batch[i].source)
      ];
      Map<int, RefineResult> result;
      var by = 'Gemini';
      if (online) {
        try {
          result = await refineLines(settings.geminiKey, settings.geminiModel, items, glossary: settings.glossary);
        } on Object catch (e) {
          unawaited(network.check()); // was it the connection? decide online/offline for what follows
          if (!local) rethrow;
          refineNote = 'Gemini không dùng được ($e), chuyển sang AI trên máy';
          notifyListeners();
          by = 'AI trên máy';
          result = await refineLocal(localAi.llm, items);
        }
      } else {
        by = 'AI trên máy';
        result = await refineLocal(localAi.llm, items);
      }
      for (final e in result.entries) {
        if (e.key < 0 || e.key >= batch.length) continue;
        final l = batch[e.key];
        l.original = applyGlossary(e.value.original, settings.glossary);
        l.translated = e.value.translation;
        l.refined = true;
      }
      refineNote = '$by đã tinh chỉnh ${result.length} câu';
      notifyListeners();
      return result.length;
    } on Object catch (e) {
      refineNote = 'Tinh chỉnh lỗi: $e';
      notifyListeners();
      return 0;
    } finally {
      _refining = false;
    }
  }

  /// After Stop: refine whatever is left, then rewrite the saved file with the improved text.
  Future<void> _finalRefine(List<Line> sessionLines, String path) async {
    final canOnline = settings.geminiKey.isNotEmpty && !settings.offlineMode && network.online.value;
    if (!settings.refine || (!canOnline && !localAi.llm.available)) return;
    _set('Đang tinh chỉnh bản dịch...');
    var total = 0;
    for (var round = 0; round < 8; round++) {
      final n = await _refineBatch(sessionLines, everything: true, allowLocal: true);
      if (n == 0) break;
      total += n;
    }
    if (total > 0) {
      await File(path).writeAsString(transcriptText(sessionLines));
      _set('Đã lưu bản ghi (đã tinh chỉnh $total câu)');
    } else if (state == EngineState.idle) {
      _set('Đã lưu bản ghi');
    }
  }

  void togglePause() {
    if (state != EngineState.running) return;
    paused = !paused;
    if (paused) {
      for (final e in _segmenters.entries) {
        final seg = e.value.flush();
        if (seg != null) _enqueue(e.key, seg);
      }
    }
    _set(paused ? 'Đã tạm dừng' : 'Đang nghe...');
  }

  void _saveDraft() {
    if (_sessionPath == null || lines.isEmpty) return;
    File(_sessionPath!).writeAsString(transcriptText(lines)).catchError((Object _) => File(_sessionPath!));
  }

  /// After 20 s with the microphone on, warn if it has produced (almost) no signal at all.
  void _checkMicSignal() {
    final isDesktop = Platform.isWindows;
    if ((mode == Mode.study && isDesktop) || _micChecked || elapsed < 20) return;
    _micChecked = true;
    if ((_peak['mic'] ?? 0) < 40) {
      micWarning = 'Chưa nghe thấy tiếng nào từ micro sau 20 giây. Nếu đã có người nói, hãy kiểm tra: micro không bị tắt tiếng; cấp quyền micro trong cài đặt điện thoại/máy tính; đưa máy lại gần người nói.';
      notifyListeners();
    }
  }

  void _onBlock(String source, Int16List block) {
    if (source == 'mic' && settings.micGain != 1.0) {
      final gain = settings.micGain;
      final boosted = Int16List(block.length);
      for (var i = 0; i < block.length; i++) {
        boosted[i] = (block[i] * gain).round().clamp(-32768, 32767);
      }
      block = boosted;
    }
    final segmenter = _segmenters[source];
    if (segmenter == null) return;
    if (paused) {
      levels[source]!.value = 0;
      return;
    }
    final seg = segmenter.feed(block);
    levels[source]!.value = levelMeter(segmenter.lastRms);
    if (segmenter.lastRms > (_peak[source] ?? 0)) _peak[source] = segmenter.lastRms;
    if (source == 'mic' && micWarning.isNotEmpty && segmenter.lastRms > 60) {
      micWarning = ''; // signal appeared
      notifyListeners();
    }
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
    // a laptop microphone hears people from a distance: bring quiet speech up before recognition
    if (source == 'mic') seg = Segment(normalizeGain(seg.samples), seg.start);
    final prev = _chains[source] ?? Future.value();
    _chains[source] = prev.then((_) => _process(source, seg));
  }

  Future<void> _process(String source, Segment seg) async {
    try {
      final sw = Stopwatch()..start();
      var sourceId = source; // 'sys' = đối tác, 'mic' = tôi
      String original;

      if (mode == Mode.faceToFace) {
        // Chế độ Gặp mặt: 1 mic thu xen kẽ cả 2 người
        // Dùng prompt mồi song ngữ Anh - Việt để neo đúng ngữ âm, từ vựng và dấu câu
        const prompt = 'Hello, how are you? Xin chào, cảm ơn bạn. Đây là cuộc hội thoại tiếng Việt và tiếng Anh có dấu đầy đủ, chuẩn chính tả.';
        final heard = await _workers['mic']!.transcribe(
          '',
          seg.samples,
          prompt: prompt,
        );

        if (heard.text.isEmpty) return; // im lặng hoặc hallucination

        var detectedLang = heard.lang.toLowerCase();
        // Kiểm tra thực tế xem văn bản có dấu tiếng Việt không (tránh lỗi nhận nhầm sang en)
        if (_hasVietnameseDiacritics(heard.text)) {
          detectedLang = 'vi';
        } else if (detectedLang == 'vi' && !_hasVietnameseDiacritics(heard.text)) {
          // Whisper nhận nhầm tiếng Anh không dấu thành vi -> sửa thành en để dịch sang tiếng Việt
          detectedLang = 'en';
        }

        if (detectedLang == 'en') {
          sourceId = 'sys'; // Đối tác nói tiếng Anh -> dịch sang tiếng Việt
        } else {
          sourceId = 'mic'; // Người dùng nói tiếng Việt -> dịch sang tiếng Anh
        }
        original = heard.text;
      } else if (mode == Mode.meeting) {
        // Chế độ Họp Online: Cách ly tuyệt đối cấu hình và Isolate theo từng kênh
        // Tuyệt đối KHÔNG để chế độ tự động nhận diện ngôn ngữ (auto).
        // - Kênh Loa (sys): Ép cứng model chuyên Tiếng Anh với --language=en
        // - Kênh Mic (mic): Ép cứng model đa ngôn ngữ với --language=vi kèm prompt tiếng Việt chuẩn
        if (source == 'sys') {
          sourceId = 'sys';
          final result = await _workers['sys']!.transcribe('en', seg.samples);
          original = result.text;
        } else {
          sourceId = 'mic';
          const viPrompt = 'Dưới đây là giọng nói tiếng Việt chuẩn, có dấu đầy đủ và đúng chính tả: xin chào, cảm ơn, tôi, chúng tôi, công việc, dự án, hôm nay, ngày mai.';
          final result = await _workers['mic']!.transcribe('vi', seg.samples, prompt: viPrompt);
          original = result.text;
        }
      } else {
        // Chế độ Học / Nghe giảng: Luôn là nguồn Bài giảng tiếng Anh -> dịch sang tiếng Việt
        sourceId = 'sys';
        final worker = _workers['sys'] ?? _workers['mic'];
        final result = await worker!.transcribe('en', seg.samples);
        original = result.text;
      }

      lastRecognitionSeconds = sw.elapsedMilliseconds / 1000;
      if (original.isEmpty) return;
      final src = sources[sourceId]!;
      final text = collapseRepeats(applyGlossary(original, settings.glossary));
      Line line;
      final lastLine = lines.isNotEmpty ? lines.last : null;
      if (settings.stitchSentences && lastLine != null && _shouldMergeWithPrevious(lastLine, sourceId, seg.start, text)) {
        // Ghép đoạn ngắn thành câu trước khi dịch
        lastLine.original = '${lastLine.original.trim()} ${text.trim()}';
        line = lastLine;
      } else {
        line = Line(seg.start, sourceId, text);
        final at = lines.indexWhere((l) => l.seconds > line.seconds);
        lines.insert(at < 0 ? lines.length : at, line);
      }
      notifyListeners();

      // translation runs on its own so the next segment can be recognised meanwhile
      _pendingTranslations++;
      unawaited(router.translate(line.original, src.from, src.to, offlineOnly: settings.offlineMode).then((t) {
        line.translated = t;
      }).catchError((Object e) {
        line.translated = '(lỗi dịch)';
      }).whenComplete(() {
        _pendingTranslations--;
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
    _autosave?.cancel();
    _refineTimer?.cancel();
    paused = false;
    for (final l in levels.values) {
      l.value = 0;
    }
    await _capture.stop();
    await Future.wait(_chains.values);
    _chains.clear();
    // wait (up to 10 s) for the last translations so the saved file has both languages
    for (var i = 0; i < 100 && _pendingTranslations > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    _clock.stop();
    state = EngineState.idle;
    if (lines.isEmpty) return _set('Đã dừng, không có nội dung để lưu');
    final file = File(_sessionPath!);
    await file.writeAsString(transcriptText(lines));
    lastSavedPath = file.path;
    _set('Đã lưu bản ghi');
    unawaited(_finalRefine(List.of(lines), file.path));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _autosave?.cancel();
    _refineTimer?.cancel();
    for (final w in _workers.values) {
      w.dispose();
    }
    localAi.dispose();
    network.dispose();
    super.dispose();
  }
}
