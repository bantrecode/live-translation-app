import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../audio/audio_capture.dart';
import '../config/config.dart';
import '../ai/local_ai.dart';
import '../ai/ai_router.dart';
import '../ai/gemini.dart';
import '../stt/model_manager.dart';
import '../system/network_status.dart';
import '../audio/segmenter.dart';
import '../data/services.dart';
import '../speaker/speaker_tracker.dart';
import '../stt/draft_worker.dart';
import '../stt/lang_id_worker.dart';
import '../data/library.dart';
import '../stt/stt_worker.dart';
import '../translate/translate_router.dart';

enum EngineState { idle, loading, running }

Future<Directory> recordsDir() async {
  final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/LiveTranslation');
  return dir..createSync(recursive: true);
}

/// Folder name usable as a directory name (no path characters).
String safeFolderName(String name) => name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();

/// Where a new recording goes: the folder the user picked on the Live page, created if needed.
/// An empty or unusable name means the main list.
Future<Directory> recordTargetDir(String folder) async {
  final root = await recordsDir();
  final name = safeFolderName(folder);
  if (name.isEmpty || name == '.' || name == '..') return root;
  return Directory('${root.path}/$name')..createSync(recursive: true);
}

/// capture -> segmenter -> Whisper -> translation. The recognised text is shown immediately and the
/// translation is filled in when it arrives, so slow translation never delays the next sentence.
class Engine extends ChangeNotifier {
  Engine(this.settings);
  final Settings settings;

  /// Offline toolkit (envit5 translator, local LLM); created in [init].
  late LocalAi localAi;
  late TranslateRouter router;
  var _initialised = false;

  /// Whether this device can reach the internet; online engines are used only while it can.
  final network = NetworkStatus();

  /// Must be called once before the first use (finds the bundled/downloaded offline models).
  /// Safe to call again (after models were downloaded or copied in): the offline toolkit is rebuilt.
  Future<void> init() async {
    final old = _initialised ? localAi.translator : null;
    localAi = LocalAi(await modelRoots(), settings: settings);
    router = TranslateRouter(localAi, translate,
        isOnline: () => network.online.value, onOnlineFailure: network.reportFailure);
    old?.dispose();
    localAi.translator.warmUp(); // load the offline translator now, not at the first sentence
    if (_initialised) {
      notifyListeners();
      return;
    }
    _initialised = true;
    unawaited(network.start());
    if (Platform.isAndroid) {
      unawaited(router.mobile.ensureModel('en', 'vi'));
      unawaited(router.mobile.ensureModel('vi', 'en'));
      // open the HTTPS connection to Google now: the very first request on a cold connection can take
      // several seconds while the phone is busy loading models, and would otherwise hit a sentence
      unawaited(translate('hello', 'en', 'vi').then((_) {}, onError: (Object _) {}));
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

  // ---- live draft (streaming recogniser for the other side's English) ----
  DraftWorker? _draft;
  StreamSubscription<String>? _draftSub;
  Timer? _draftTimer;
  var _draftBusy = false;
  String _draftTranslatedFor = '';

  /// Words heard so far in the sentence being spoken, and their (live) translation.
  final draftText = ValueNotifier<String>('');
  final draftTranslation = ValueNotifier<String>('');

  /// Milliseconds from end of speech to the final sentence being on screen (last sentence).
  int lastLatencyMs = 0;

  // ---- fast recognisers (Windows): Vietnamese zipformer, language id and an English batch recogniser ----
  SttWorker? _viFast;
  LangIdWorker? _lid;
  DraftWorker? _enBatch;
  var _faceFast = false;

  /// Vietnamese microphone goes through the fast zipformer (about 50 ms per sentence instead of 1.5 s).
  bool get _fastMic => _viFast != null && (mode != Mode.faceToFace || _faceFast);

  void _stopFast() {
    _viFast?.dispose();
    _lid?.dispose();
    _enBatch?.dispose();
    _viFast = null;
    _lid = null;
    _enBatch = null;
    _faceFast = false;
  }

  /// Loads the fast Vietnamese recogniser (and, for face-to-face, the language identifier and an English
  /// recogniser). Any failure just means the older Whisper path is used instead.
  Future<void> _startFast(Set<String> wanted, Mode mode) async {
    _stopFast();
    if (!Platform.isWindows || !wanted.contains('mic') || !settings.fastVietnamese) return;
    try {
      final vi = await ModelManager.ensureVietnamese(_set);
      _viFast = await SttWorker.start(vi, threads: 2);
      unawaited(_viFast!.transcribe('vi', Int16List(sampleRate)).then((_) {}, onError: (Object _) {})); // warm-up: the first real sentence is as fast as the rest
    } catch (e) {
      debugPrint('Fast Vietnamese unavailable: $e');
      return;
    }
    if (mode != Mode.faceToFace) return;
    try {
      final tiny = await ModelManager.ensure('tiny', _set);
      _lid = await LangIdWorker.start(tiny);
      final en = await ModelManager.ensureStreaming(_set, accurate: settings.draftAccurate);
      _enBatch = await DraftWorker.start(en, threads: 2);
      final silence = Int16List(sampleRate);
      unawaited(_lid!.detect(silence));
      _enBatch!.feed(silence);
      unawaited(_enBatch!.finish());
      _faceFast = true;
    } catch (e) {
      debugPrint('Fast face-to-face unavailable, using Whisper: $e');
      _lid?.dispose();
      _enBatch?.dispose();
      _lid = null;
      _enBatch = null;
    }
  }

  /// Face-to-face: both recognisers and the language identifier run at once on the sentence; the slowest
  /// takes about 0.3 s. English if the identifier says so, otherwise Vietnamese.
  Future<({String text, String lang})> _faceToFaceFast(Segment seg) async {
    final vi = _viFast!.transcribe('vi', seg.samples);
    _enBatch!.feed(seg.samples);
    final en = _enBatch!.finish();
    final lid = _lid!.detect(seg.samples);
    final viText = (await vi).text;
    final enText = await en;
    final lang = (await lid).toLowerCase();
    var english = lang == 'en';
    if (!english && viText.split(' ').length >= 3 && !_hasVietnameseDiacritics(viText)) english = true;
    if (english && enText.isEmpty && viText.isNotEmpty) english = false;
    if (!english && viText.isEmpty && enText.isNotEmpty) english = true;
    return english ? (text: enText, lang: 'en') : (text: viText, lang: 'vi');
  }

  // ---- who is talking (voice clustering) ----
  SpeakerEmbedder? _embedder;
  final _speakers = SpeakerTracker();
  final speakerNames = <int, String>{};

  /// Display name of speaker [n]: the name the user gave, or "Người n".
  String speakerName(int n) => speakerNames[n] ?? 'Người $n';

  /// Renames a speaker everywhere (existing lines and the saved file).
  void renameSpeaker(int n, String name) {
    final clean = name.trim();
    if (clean.isEmpty) {
      speakerNames.remove(n);
    } else {
      speakerNames[n] = clean;
    }
    for (final l in lines) {
      if (l.speaker == n) l.speakerLabel = speakerName(n);
    }
    notifyListeners();
  }

  /// Labels appear once at least two voices have been heard (a single person stays "Đối tác"/"Tôi").
  void _applySpeakerLabels() {
    if (_speakers.count < 2) return;
    for (final l in lines) {
      if (l.speaker > 0) l.speakerLabel = speakerName(l.speaker);
    }
  }

  /// Loads the voice model (downloads ~26 MB once). Failure only means no speaker labels.
  Future<void> _startSpeakers(Mode mode) async {
    _embedder?.dispose();
    _embedder = null;
    _stopFast();
    _speakers.reset();
    speakerNames.clear();
    if (!settings.detectSpeakers) return;
    try {
      final path = await ModelManager.ensureSpeaker(_set);
      _embedder = await SpeakerEmbedder.start(path);
    } catch (e) {
      debugPrint('Speaker detection unavailable: $e');
    }
  }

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

  /// Thêm một câu nhận diện được từ ô chat màn hình (OCR). Câu hiện trong màn hình Trực tiếp, nhưng được
  /// lưu thành BẢN RIÊNG ([_ocrRecord]) và không lẫn vào bản ghi âm bài học (xem [_speechLines]).
  ///
  /// The original can be shown at once (no [translated]) and the translation filled in later with
  /// [setChatTranslation], using the handle returned here.
  Object addChatLine(String original, [String? translated]) {
    final line = Line(elapsed, 'chat', original)..translated = translated;
    lines.add(line);
    // the OCR record has its own clock, so its time stamps start at 00:00 whether or not anything is recording
    _ocrClock ??= Stopwatch()..start();
    final record = Line(_ocrClock!.elapsedMilliseconds / 1000, 'chat', original)..translated = translated;
    _ocrRecord.add(record);
    unawaited(_writeOcrRecord());
    notifyListeners();
    return (line, record);
  }

  /// Fills in the translation of a line added with [addChatLine] (the handle it returned).
  void setChatTranslation(Object? handle, String translated) {
    if (handle is! (Line, Line)) return;
    handle.$1.translated = translated;
    handle.$2.translated = translated;
    unawaited(_writeOcrRecord());
    notifyListeners();
  }

  // ---- the OCR scan session is saved as its own record, apart from the lesson recording ----
  final _ocrRecord = <Line>[];
  Stopwatch? _ocrClock;
  String? _ocrPath;

  /// The lines of the spoken recording only (without the screen-text lines).
  List<Line> get _speechLines => lines.where((l) => l.source != 'chat').toList();

  Future<void> _ocrWriting = Future.value();

  /// Writes are queued one after another: two writes running at once could both pick a file name
  /// (a different second under load) and split one scan session over two files.
  Future<void> _writeOcrRecord() => _ocrWriting = _ocrWriting.then((_) => _writeOcrRecordNow());

  Future<void> _writeOcrRecordNow() async {
    if (_ocrRecord.isEmpty) return;
    try {
      if (_ocrPath == null) {
        final dir = await recordTargetDir(settings.recordFolder);
        final t = DateTime.now();
        String two(int n) => n.toString().padLeft(2, '0');
        _ocrPath = '${dir.path}/ocr_${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}.txt';
      }
      await File(_ocrPath!).writeAsString(transcriptText(_ocrRecord));
    } catch (e) {
      debugPrint('OCR record not saved: $e');
    }
  }

  /// The scan frame was closed (with the app's button or the X on the frame): finish and save the OCR
  /// record. The next scan starts a fresh one.
  Future<void> endOcrSession() async {
    await _writeOcrRecord();
    final path = _ocrPath;
    final had = _ocrRecord.isNotEmpty;
    _ocrRecord.clear();
    _ocrClock = null;
    _ocrPath = null;
    if (had && path != null) {
      lastSavedPath = path; // the Records page picks it up
      notifyListeners();
    }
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

  // spellings of the folder being recorded into, read when a session starts
  var _folderGlossary = '';
  String get _glossary => combineGlossary(settings.glossary, _folderGlossary);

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

      // split the CPU between the recognisers instead of letting them fight over every core
      final cores = Platform.numberOfProcessors;
      // phones are big.LITTLE: more than 4 threads lands on slow cores and starves the UI/network, so cap it there
      final threads = ((cores - 2) ~/ wanted.length).clamp(2, Platform.isAndroid ? 4 : 8);

      // Clean up workers no longer needed
      _workers.removeWhere((id, w) {
        final keep = wanted.contains(id);
        if (!keep) {
          w.dispose();
          _activeWorkerModel.remove(id);
        }
        return !keep;
      });

      // streaming recogniser first: in turbo mode it replaces Whisper for the other side (faster start too)
      await _startDraft(wanted, mode);
      await _startFast(wanted, mode);
      await _startSpeakers(mode);

      // Spawn separate dedicated worker isolates for each stream
      for (final id in wanted) {
        if (id == 'mic' && _fastMic) {
          _workers.remove('mic')?.dispose();
          _activeWorkerModel.remove('mic');
          continue;
        }
        if (id == 'sys' && settings.turbo && _draft != null) {
          _workers.remove('sys')?.dispose();
          _activeWorkerModel.remove('sys');
          continue;
        }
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
      final onlineNow = _onlineSttReady;
      double cap(double sec) => onlineNow && sec > _onlineMaxSegmentSec ? _onlineMaxSegmentSec : sec;
      _segmenters.clear();
      for (final id in wanted) {
        if (mode == Mode.faceToFace) {
          // Chế độ Gặp mặt: 1 mic giữa 2 người, hội thoại trực tiếp liên tục.
          _segmenters[id] = Segmenter(
            _clock,
            speechRms: settings.micRms,
            adaptive: true,
            endSilenceSec: fast ? (_faceFast ? 0.5 : 0.65) : 0.85, // đủ nhịp thở tiếng Việt, không cắt cụt giữa chừng
            minSpeechSec: 0.25,
            maxSegmentSec: cap(12.0),
          );
        } else if (mode == Mode.meeting) {
          // Chế độ Họp Online: Kênh Loa và Mic hoàn toàn độc lập
          _segmenters[id] = id == 'mic'
              ? Segmenter(
                  _clock,
                  speechRms: settings.micRms,
                  adaptive: true,
                  endSilenceSec: fast ? (_fastMic ? 0.5 : 0.65) : 0.85, // Cho câu tiếng Việt đủ thời gian lấy hơi
                  minSpeechSec: 0.25,
                  maxSegmentSec: cap(10.0),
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
            maxSegmentSec: cap(10.0),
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
      final dir = await recordTargetDir(settings.recordFolder);
      _folderGlossary = readFolderGlossary(await recordsDir(), safeFolderName(settings.recordFolder));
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

  /// English text of a sentence of the other side. Turbo: the streaming text, no Whisper at all.
  /// Otherwise Whisper decides (the streaming text was only a live preview).
  Future<String> _englishText(Segment seg, Future<String>? draftEnd, {SttWorker? fallbackWorker}) async {
    final streamed = draftEnd == null ? '' : await draftEnd;
    if (settings.turbo && streamed.isNotEmpty) return streamed;
    final worker = _workers['sys'] ?? fallbackWorker;
    if (worker == null) return streamed;
    final result = await worker.transcribe('en', seg.samples);
    return result.text;
  }

  /// Starts the streaming recogniser (Windows loudspeaker stream / lecture mode only). Failure is
  /// harmless: the app simply works as before, without the live draft.
  Future<void> _startDraft(Set<String> wanted, Mode mode) async {
    _stopDraft();
    if (!wanted.contains('sys') || !(settings.liveDraft || settings.turbo)) return;
    try {
      final paths = await ModelManager.ensureStreaming(_set, accurate: settings.draftAccurate);
      final draft = await DraftWorker.start(paths, threads: 2);
      _draft = draft;
      _draftSub = draft.partial.stream.listen(_onDraft);
    } catch (e) {
      _draft = null;
      debugPrint('Live draft unavailable: $e');
    }
  }

  void _stopDraft() {
    _draftTimer?.cancel();
    _draftSub?.cancel();
    _draftSub = null;
    _draft?.dispose();
    _draft = null;
    draftText.value = '';
    draftTranslation.value = '';
    _draftTranslatedFor = '';
  }

  void _onDraft(String text) {
    if (paused) return;
    draftText.value = applyGlossary(text, _glossary);
    if (text.isEmpty) {
      draftTranslation.value = '';
      return;
    }
    // translate while speaking, but at most one request at a time and about every 200 ms
    // (Google answers in ~0.15 s, so a shorter wait gets the live translation out sooner without piling up requests)
    _draftTimer ??= Timer(const Duration(milliseconds: 200), () {
      _draftTimer = null;
      unawaited(_translateDraft());
    });
  }

  Future<void> _translateDraft() async {
    final text = draftText.value;
    if (_draftBusy || text.isEmpty || text == _draftTranslatedFor) return;
    _draftBusy = true;
    try {
      final r = await router.translate(text, 'en', 'vi', offlineOnly: settings.offlineMode);
      // ignore a result for text that has already been closed
      if (draftText.value.isNotEmpty) {
        draftTranslation.value = r;
        _draftTranslatedFor = text;
      }
    } catch (_) {
    } finally {
      _draftBusy = false;
    }
    if (draftText.value.isNotEmpty && draftText.value != _draftTranslatedFor) {
      _draftTimer ??= Timer(const Duration(milliseconds: 250), () {
        _draftTimer = null;
        unawaited(_translateDraft());
      });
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
            !l.translated!.startsWith('(lỗi dịch') &&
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
          result = await refineLines(settings.geminiKey, settings.geminiModel, items, glossary: _glossary);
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
        l.original = applyGlossary(e.value.original, _glossary);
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
    final speech = _speechLines;
    if (_sessionPath == null || speech.isEmpty) return;
    File(_sessionPath!).writeAsString(transcriptText(speech)).catchError((Object _) => File(_sessionPath!));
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
    if (source == 'sys' && !paused) _draft?.feed(block);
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
    // the sentence is over: close the streaming utterance (its text is the instant result in turbo mode)
    final draftEnd = (source == 'sys' && _draft != null) ? _draft!.finish() : null;
    if (draftEnd != null) {
      draftText.value = '';
      draftTranslation.value = '';
    }
    if (_isEcho(source, seg)) return;
    // voice embedding runs in parallel with recognition (the other side, or both people in face-to-face)
    final voice = (_embedder != null && (source == 'sys' || mode == Mode.faceToFace)) ? _embedder!.embed(seg.samples) : null;
    // a laptop microphone hears people from a distance: bring quiet speech up before recognition
    if (source == 'mic') seg = Segment(normalizeGain(seg.samples), seg.start, rms: seg.rms);
    final prev = _chains[source] ?? Future.value();
    _chains[source] = prev.then((_) => _process(source, seg, draftEnd, voice));
  }

  // ---- online speech recognition (Android): Gemini first, the on-device model is the fallback ----
  var _onlineSttFails = 0;

  /// Segments quieter than this (RMS of the raw capture) are treated as background and not sent.
  double get _minOnlineRms => settings.micRms * 1.5;

  /// Online recognition cost grows with the audio length, so while it is on, long sentences are cut sooner
  /// (at a breath pause once past 60% of this) to keep every result a few seconds away.
  static const _onlineMaxSegmentSec = 5.0;
  var _onlineSttPausedUntil = DateTime.fromMillisecondsSinceEpoch(0);

  /// True while speech should go to Gemini: Android only, switched on, a key, not in offline mode, network up.
  bool get _onlineSttReady =>
      Platform.isAndroid &&
      settings.onlineStt &&
      !settings.offlineMode &&
      settings.geminiKey.isNotEmpty &&
      network.online.value &&
      DateTime.now().isAfter(_onlineSttPausedUntil);

  /// Recognises [seg] with Gemini. Null = not available or it failed (the caller then uses the on-device
  /// model); an empty text = Gemini heard no speech. Three failures in a row pause it for a minute so a bad
  /// key or a bad connection never slows every sentence.
  Future<({String text, String lang})?> _onlineHeard(Segment seg, {String hint = ''}) async {
    if (!_onlineSttReady) return null;
    // a far-away voice or room chatter reaches the mic much quieter than someone speaking to the phone:
    // skip it without even calling Gemini (faster, and no invented words)
    if (seg.rms > 0 && seg.rms < _minOnlineRms) {
      debugPrint('[stt] skipped, too quiet (rms ${seg.rms.toStringAsFixed(0)} < ${_minOnlineRms.toStringAsFixed(0)})');
      return (text: '', lang: hint);
    }
    try {
      final sw = Stopwatch()..start();
      // speech to text wants the fastest model: flash-lite unless the user picked a specific one
      final model = (settings.geminiModel.isEmpty || settings.geminiModel == geminiAuto) ? geminiFallbackModels.first : settings.geminiModel;
      final text = await geminiTranscribe(settings.geminiKey, model, seg.samples, hint: hint).timeout(const Duration(seconds: 12));
      debugPrint('[stt] online ${sw.elapsedMilliseconds}ms model=${GeminiModels.lastUsed} rms=${seg.rms.toStringAsFixed(0)}');
      _onlineSttFails = 0;
      if (isNoiseTranscript(text)) {
        if (text.isNotEmpty) debugPrint('[stt] dropped as noise: "$text"');
        return (text: '', lang: hint);
      }
      final lang = hint.isNotEmpty ? hint : (_hasVietnameseDiacritics(text) ? 'vi' : 'en');
      return (text: text, lang: lang);
    } catch (e) {
      debugPrint('[stt] online failed, using the on-device model: $e');
      if (++_onlineSttFails >= 3) {
        _onlineSttFails = 0;
        _onlineSttPausedUntil = DateTime.now().add(const Duration(minutes: 1));
      }
      return null;
    }
  }

  Future<void> _process(String source, Segment seg, [Future<String>? draftEnd, Future<List<double>?>? voice]) async {
    try {
      final sw = Stopwatch()..start();
      var sourceId = source; // 'sys' = đối tác, 'mic' = tôi
      String original;

      if (mode == Mode.faceToFace) {
        // Chế độ Gặp mặt: 1 mic thu xen kẽ cả 2 người
        // Dùng prompt mồi song ngữ Anh - Việt để neo đúng ngữ âm, từ vựng và dấu câu
        const prompt = 'Hello, how are you? Xin chào, cảm ơn bạn. Đây là cuộc hội thoại tiếng Việt và tiếng Anh có dấu đầy đủ, chuẩn chính tả.';
        final heard = await _onlineHeard(seg) ??
            (_faceFast
                ? await _faceToFaceFast(seg)
                : await _workers['mic']!.transcribe('', seg.samples, prompt: prompt));

        if (heard.text.isEmpty) return; // im lặng hoặc hallucination

        var detectedLang = heard.lang.toLowerCase();
        // only English and Vietnamese are expected: Whisper "hears" Thai/Chinese/etc. in noise, so drop those
        if (detectedLang.isNotEmpty && detectedLang != 'en' && detectedLang != 'vi') return;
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
          original = await _englishText(seg, draftEnd);
        } else {
          sourceId = 'mic';
          const viPrompt = 'Dưới đây là giọng nói tiếng Việt chuẩn, có dấu đầy đủ và đúng chính tả: xin chào, cảm ơn, tôi, chúng tôi, công việc, dự án, hôm nay, ngày mai.';
          final online = await _onlineHeard(seg, hint: 'vi');
          final result = online ??
              (_fastMic
                  ? await _viFast!.transcribe('vi', seg.samples)
                  : await _workers['mic']!.transcribe('vi', seg.samples, prompt: viPrompt));
          original = result.text;
        }
      } else {
        // Chế độ Học / Nghe giảng: Luôn là nguồn Bài giảng tiếng Anh -> dịch sang tiếng Việt
        sourceId = 'sys';
        final online = await _onlineHeard(seg, hint: 'en');
        original = online != null ? online.text : await _englishText(seg, draftEnd, fallbackWorker: _workers['mic']);
      }

      lastRecognitionSeconds = sw.elapsedMilliseconds / 1000;
      lastLatencyMs = sw.elapsedMilliseconds;
      debugPrint('[stt] mode=$mode src=$sourceId ${(seg.samples.length / sampleRate).toStringAsFixed(1)}s ${sw.elapsedMilliseconds}ms "$original"');
      if (original.isEmpty) return;
      final src = sources[sourceId]!;
      final text = collapseRepeats(applyGlossary(original, _glossary));
      var spk = 0;
      final emb = voice == null ? null : await voice;
      if (emb != null) spk = _speakers.assign(emb, seg.samples.length / sampleRate);
      Line line;
      final lastLine = lines.isNotEmpty ? lines.last : null;
      if (settings.stitchSentences && lastLine != null && lastLine.speaker == spk && _shouldMergeWithPrevious(lastLine, sourceId, seg.start, text)) {
        // Ghép đoạn ngắn thành câu trước khi dịch
        lastLine.original = '${lastLine.original.trim()} ${text.trim()}';
        line = lastLine;
      } else {
        line = Line(seg.start, sourceId, text);
        line.speaker = spk;
        final at = lines.indexWhere((l) => l.seconds > line.seconds);
        lines.insert(at < 0 ? lines.length : at, line);
      }
      _applySpeakerLabels();
      notifyListeners();

      // translation runs on its own so the next segment can be recognised meanwhile
      _pendingTranslations++;
      unawaited(_translateWithRetry(line.original, src.from, src.to).then((t) {
        line.translated = t;
      }).catchError((Object e) {
        line.translated = (settings.offlineMode && !localAi.translator.available && Platform.isWindows)
            ? '(lỗi dịch: chưa có bộ dịch offline — vào Cài đặt để tải, hoặc tắt chế độ offline)'
            : '(lỗi dịch)';
      }).whenComplete(() {
        _pendingTranslations--;
        notifyListeners();
      }));
    } catch (e) {
      _set('Lỗi nhận diện: $e');
    }
  }

  /// One sentence must never stay on "Đang dịch…" for ever: every attempt is time-limited and a failed
  /// one is retried once after a short pause (a brief network hiccup is common on a phone).
  Future<String> _translateWithRetry(String text, String from, String to) async {
    final sw = Stopwatch()..start();
    Future<String> once(int attempt) async {
      try {
        final r = await router.translate(text, from, to, offlineOnly: settings.offlineMode).timeout(const Duration(seconds: 16));
        debugPrint('[translate] ok #$attempt ${sw.elapsedMilliseconds}ms via ${router.lastEngine} (${text.length} chars)');
        return r;
      } catch (e) {
        debugPrint('[translate] FAIL #$attempt ${sw.elapsedMilliseconds}ms $e (online=${network.online.value})');
        rethrow;
      }
    }

    try {
      return await once(1);
    } catch (_) {
      await Future<void>.delayed(const Duration(seconds: 1));
      return once(2);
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
    _stopDraft();
    await Future.wait(_chains.values);
    _embedder?.dispose();
    _embedder = null;
    _chains.clear();
    // wait (up to 10 s) for the last translations so the saved file has both languages
    for (var i = 0; i < 100 && _pendingTranslations > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    _clock.stop();
    state = EngineState.idle;
    final speech = _speechLines;
    if (speech.isEmpty) return _set('Đã dừng, không có nội dung để lưu');
    final file = File(_sessionPath!);
    await file.writeAsString(transcriptText(speech));
    lastSavedPath = file.path;
    _set('Đã lưu bản ghi');
    unawaited(_finalRefine(speech, file.path));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _autosave?.cancel();
    _refineTimer?.cancel();
    for (final w in _workers.values) {
      w.dispose();
    }
    _stopDraft();
    _stopFast();
    _embedder?.dispose();
    localAi.dispose();
    network.dispose();
    super.dispose();
  }
}
