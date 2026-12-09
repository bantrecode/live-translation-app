import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../translate/translate_router.dart';

enum TranslationDirection {
  enToVi('en', 'vi', 'Anh ➔ Việt'),
  autoToVi('auto', 'vi', 'Tự động ➔ Việt'),
  viToEn('vi', 'en', 'Việt ➔ Anh');

  const TranslationDirection(this.from, this.to, this.label);
  final String from;
  final String to;
  final String label;
}

/// Single log entry for screen OCR and its rolling translation.
class OcrLogItem {
  OcrLogItem({
    required this.timestamp,
    required this.original,
    required this.translated,
    this.isTranslating = false,
  });

  final DateTime timestamp;
  final String original;
  String translated;
  bool isTranslating;

  String get formattedTime =>
      '${timestamp.hour.toString().padLeft(2, '0')}:'
      '${timestamp.minute.toString().padLeft(2, '0')}:'
      '${timestamp.second.toString().padLeft(2, '0')}';
}

/// Deduplication & incremental diff logic.
///
/// Ensures each chat message/sentence is emitted EXACTLY ONCE.
/// Prevents repeating the same text block over and over.
class OcrDeduplicator {
  final List<String> _emittedHistory = [];

  /// Resets the deduplication history.
  void reset() {
    _emittedHistory.clear();
  }

  static String normalize(String s) {
    return s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  }

  /// Calculates simple token / character similarity ratio between 0.0 and 1.0.
  static double similarity(String s1, String s2) {
    final n1 = normalize(s1);
    final n2 = normalize(s2);
    if (n1 == n2) return 1.0;
    if (n1.isEmpty || n2.isEmpty) return 0.0;

    // Check if one contains the other
    if (n1.contains(n2) || n2.contains(n1)) {
      final shorter = n1.length < n2.length ? n1.length : n2.length;
      final longer = n1.length > n2.length ? n1.length : n2.length;
      return shorter / longer;
    }

    // Levenshtein distance approximation for short lines
    int matches = 0;
    final minLen = n1.length < n2.length ? n1.length : n2.length;
    for (int i = 0; i < minLen; i++) {
      if (n1[i] == n2[i]) matches++;
    }
    final maxLen = n1.length > n2.length ? n1.length : n2.length;
    return matches / maxLen;
  }

  bool _isNoiseLine(String line) {
    final trimmed = line.trim();
    if (trimmed.length < 2) return true;

    // Pure size pattern like "101 KB", "20,776 KB", "1.5 MB", "334 x 409 px"
    if (RegExp(r'^\d+(\s*x\s*\d+)?\s*(px|b|kb|mb|gb|bytes)?$', caseSensitive: false).hasMatch(trimmed)) {
      return true;
    }
    // Pure standalone date/time like "10/21/2026", "12:43 AM", "15 giSy", "15 giây"
    if (RegExp(r'^\d+([/-]\d+)*(\s+\d+:\d+)?(\s*(am|pm|gi[a-z]*|s|m))?$', caseSensitive: false).hasMatch(trimmed)) {
      return true;
    }
    // Window manager or overlay title fragments that might accidentally be captured
    if (trimmed.contains('Khung quét chat') || trimmed.contains('Giü Ch') || trimmed.contains('px')) {
      return true;
    }
    // Single-word OCR artifact / icon hallucination (e.g. Evéraa, icon glyphs)
    if (!trimmed.contains(' ') && (trimmed.length < 3 || RegExp(r'[^a-zA-Z0-9\s]').hasMatch(trimmed))) {
      return true;
    }
    return false;
  }

  /// Fixes common Vietnamese character corruptions caused when English OCR scans Vietnamese text.
  static String fixOcrDiacritics(String text) {
    var s = text;
    final replacements = {
      RegExp(r'\bCuec\b'): 'Cuộc',
      RegExp(r'\bcuec\b'): 'cuộc',
      RegExp(r'\bgqi\b'): 'gọi',
      RegExp(r'\bGqi\b'): 'Gọi',
      RegExp(r'\bgoi\b'): 'gọi',
      RegExp(r'\bGoi\b'): 'Gọi',
      RegExp(r'\bdién\b'): 'diễn',
      RegExp(r'\bDién\b'): 'Diễn',
      RegExp(r'\bdiên\b'): 'diễn',
      RegExp(r'\bDiên\b'): 'Diễn',
      RegExp(r'\bgiSy\b'): 'giây',
      RegExp(r'\bGiSy\b'): 'Giây',
      RegExp(r'\bIai\b'): 'lại',
      RegExp(r'\blai\b'): 'lại',
      RegExp(r'\bGiü\b'): 'Giữ',
      RegExp(r'\bgiü\b'): 'giữ',
      RegExp(r'\bdang\b'): 'đang',
      RegExp(r'\bDang\b'): 'Đang',
      RegExp(r'\btoån\b'): 'toàn',
      RegExp(r'\bbö\b'): 'bộ',
      RegExp(r'\bbao phi\b'): 'bao phủ',
      RegExp(r'\bnso\b'): 'nó',
      RegExp(r'\bkhong\b'): 'không',
      RegExp(r'\bnguoi\b'): 'người',
      RegExp(r'\bduoc\b'): 'được',
      RegExp(r'\bDan L[eéè]\b'): 'Dan Lê',
    };

    replacements.forEach((pattern, replacement) {
      s = s.replaceAll(pattern, replacement);
    });
    return s;
  }

  List<String> _cleanLines(String raw) {
    return raw
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !_isNoiseLine(l))
        .map(fixOcrDiacritics)
        .toList();
  }

  bool _isLineInHistory(String candidate) {
    final normCandidate = normalize(candidate);
    if (normCandidate.isEmpty) return true;

    for (final past in _emittedHistory) {
      final normPast = normalize(past);
      if (normPast == normCandidate) return true;
      if (similarity(normCandidate, normPast) >= 0.80) return true;
    }
    return false;
  }

  /// Evaluates [currentRaw] against all previously emitted lines.
  /// If there are NO new lines, returns `null` (zero duplicates).
  /// If new lines are found, returns only those new lines.
  String? extractNewText(String currentRaw) {
    final lines = _cleanLines(currentRaw);
    if (lines.isEmpty) return null;

    final newLines = <String>[];
    for (final line in lines) {
      if (!_isLineInHistory(line)) {
        newLines.add(line);
      }
    }

    if (newLines.isEmpty) {
      return null; // All lines were already emitted -> zero duplicate
    }

    // Record to history (keep recent 200 items to avoid unbounded memory)
    for (final line in newLines) {
      _emittedHistory.add(line);
      if (_emittedHistory.length > 200) {
        _emittedHistory.removeAt(0);
      }
    }

    return newLines.join('\n');
  }
}

/// Appends translated OCR records to a session log file in Documents/LiveTranslation/.
class OcrLogWriter {
  File? _file;

  String? get filePath => _file?.path;

  /// Ensures log file is created for this session.
  Future<File> getOrCreateFile() async {
    if (_file != null) return _file!;

    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}${Platform.pathSeparator}LiveTranslation');
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }

    final now = DateTime.now();
    final ymd = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final hms = '${now.hour.toString().padLeft(2, '0')}-${now.minute.toString().padLeft(2, '0')}-${now.second.toString().padLeft(2, '0')}';
    _file = File('${dir.path}${Platform.pathSeparator}ocr_${ymd}_$hms.txt');
    return _file!;
  }

  /// Appends a new entry to the log file in the required format:
  /// `[HH:mm:ss]`
  /// `Original: <Chữ gốc>`
  /// `Translated: <Bản dịch>`
  Future<void> appendLog({
    required DateTime timestamp,
    required String original,
    required String translated,
  }) async {
    try {
      final file = await getOrCreateFile();
      final timeStr =
          '${timestamp.hour.toString().padLeft(2, '0')}:'
          '${timestamp.minute.toString().padLeft(2, '0')}:'
          '${timestamp.second.toString().padLeft(2, '0')}';

      final content = '[$timeStr]\nOriginal: $original\nTranslated: $translated\n\n';
      await file.writeAsString(content, mode: FileMode.append, flush: true);
    } catch (e) {
      debugPrint('Error writing OCR log: $e');
    }
  }

  /// Resets writer to start a new file on the next scan session.
  void resetSession() {
    _file = null;
  }
}

/// Native WinRT OCR bridge via MethodChannel.
class NativeOcrService {
  static const MethodChannel _channel = MethodChannel('lt/win_ocr');

  /// Captures screen rect using client coordinates and performs Windows.Media.Ocr.
  Future<Map<String, dynamic>?> captureAndOcr({
    required double clientX,
    required double clientY,
    required double clientW,
    required double clientH,
    required double scale,
    String? language,
  }) async {
    if (!Platform.isWindows) return null;
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('captureAndOcr', {
        'client_x': clientX,
        'client_y': clientY,
        'client_w': clientW,
        'client_h': clientH,
        'scale': scale,
        'language': language ?? '',
      });
      if (res == null) return null;
      return Map<String, dynamic>.from(res);
    } catch (e) {
      debugPrint('Native captureAndOcr error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Chụp ảnh và OCR theo tọa độ tuyệt đối trên bất kỳ màn hình nào (Màn hình 1 hoặc Màn hình 2)
  Future<Map<String, dynamic>?> captureAndOcrAbsolute({
    required int x,
    required int y,
    required int width,
    required int height,
    String? language,
  }) async {
    if (!Platform.isWindows) return null;
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('captureAndOcr', {
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'language': language ?? '',
      });
      if (res == null) return null;
      return Map<String, dynamic>.from(res);
    } catch (e) {
      debugPrint('Native captureAndOcrAbsolute error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Hiển thị khung ngắm độc lập native (kéo thả tự do giữa các màn hình)
  Future<bool> showTargetFrame() async {
    if (!Platform.isWindows) return false;
    try {
      final res = await _channel.invokeMethod<bool>('showTargetFrame');
      return res ?? false;
    } catch (e) {
      debugPrint('showTargetFrame error: $e');
      return false;
    }
  }

  /// Ẩn khung ngắm độc lập
  Future<bool> hideTargetFrame() async {
    if (!Platform.isWindows) return false;
    try {
      final res = await _channel.invokeMethod<bool>('hideTargetFrame');
      return res ?? false;
    } catch (e) {
      debugPrint('hideTargetFrame error: $e');
      return false;
    }
  }

  /// Kiểm tra khung ngắm độc lập có đang hiển thị không
  Future<bool> isTargetFrameVisible() async {
    if (!Platform.isWindows) return false;
    try {
      final res = await _channel.invokeMethod<bool>('isTargetFrameVisible');
      return res ?? false;
    } catch (e) {
      return false;
    }
  }

  /// Lấy tọa độ thực tế của khung ngắm trên màn hình hiện tại (Màn hình 1 hoặc Màn hình 2)
  Future<Map<String, int>?> getTargetFrameRect() async {
    if (!Platform.isWindows) return null;
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getTargetFrameRect');
      if (res == null || res.isEmpty) return null;
      return {
        'x': (res['x'] as num).toInt(),
        'y': (res['y'] as num).toInt(),
        'width': (res['width'] as num).toInt(),
        'height': (res['height'] as num).toInt(),
      };
    } catch (e) {
      debugPrint('getTargetFrameRect error: $e');
      return null;
    }
  }

  /// Trạng thái quét của khung độc lập native
  Future<bool> isTargetFrameScanning() async {
    if (!Platform.isWindows) return false;
    try {
      final res = await _channel.invokeMethod<bool>('isTargetFrameScanning');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Bật/Tắt quét trên khung độc lập native
  Future<bool> setTargetFrameScanning(bool scanning) async {
    if (!Platform.isWindows) return false;
    try {
      final res = await _channel.invokeMethod<bool>('setTargetFrameScanning', scanning);
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Lists OCR language recognizers installed in Windows (e.g. en-US, vi-VN).
  Future<List<Map<String, String>>> getAvailableLanguages() async {
    if (!Platform.isWindows) return [];
    try {
      final res = await _channel.invokeMethod<List<dynamic>>('getAvailableLanguages');
      if (res == null) return [];
      return res.map((item) {
        final m = Map<dynamic, dynamic>.from(item as Map);
        return {
          'tag': m['tag']?.toString() ?? '',
          'name': m['name']?.toString() ?? '',
        };
      }).toList();
    } catch (e) {
      debugPrint('Native getAvailableLanguages error: $e');
      return [];
    }
  }
}

/// Main controller coordinating the Overlay scanning, deduplication, translation, and logging.
class ScreenOcrController extends ChangeNotifier {
  ScreenOcrController({
    required this.translator,
    this.onOcrSentence,
    this.onOcrDetected,
    this.onOcrTranslated,
    this.onSessionEnded,
    this.writeLog = true,
    NativeOcrService? nativeService,
  })  : _native = nativeService ?? NativeOcrService(),
        _deduplicator = OcrDeduplicator(),
        _logWriter = OcrLogWriter();

  final TextTranslator translator;
  final void Function(String original, String translated)? onOcrSentence;

  /// Fast path: called the moment new text is read from the screen (before it is translated). Returns a
  /// handle that is passed back to [onOcrTranslated] when the translation is ready, so the original shows
  /// at once and the translation fills in a fraction of a second later.
  final Object? Function(String original)? onOcrDetected;
  final void Function(Object? handle, String translated)? onOcrTranslated;

  /// Called once each time the scan frame goes away, whether it was closed from the app or with the X on
  /// the frame itself. The owner uses it to finish and save the OCR session.
  final VoidCallback? onSessionEnded;

  /// Also append every sentence to the controller's own `ocr_*.txt` log. Turn off when the owner keeps the
  /// OCR session record itself (the app does, in the standard transcript format).
  final bool writeLog;
  final NativeOcrService _native;
  final OcrDeduplicator _deduplicator;
  final OcrLogWriter _logWriter;

  Timer? _timer;
  bool _isScanning = false;
  bool _isProcessing = false;
  // A scan is a screenshot plus Windows OCR (about 0.1-0.3 s) and only translates text it has not seen, so a
  // short interval costs little and cuts the average wait for new text from ~0.75 s to ~0.35 s.
  Duration _interval = const Duration(milliseconds: 700);

  bool _targetFrameActive = false;
  bool get isTargetFrameActive => _targetFrameActive;

  /// Bật / Tắt khung ngắm độc lập native (bay tự do giữa 2 màn hình)
  Future<void> toggleTargetFrame() async {
    if (!Platform.isWindows) return;
    _targetFrameActive = !_targetFrameActive;
    if (_targetFrameActive) {
      await _native.showTargetFrame();
      startScanning();
    } else {
      await _native.hideTargetFrame();
      stopScanning();
    }
    notifyListeners();
  }

  Future<void> showTargetFrame() async {
    if (!Platform.isWindows) return;
    _targetFrameActive = true;
    await _native.showTargetFrame();
    startScanning();
    _startFrameWatch();
    notifyListeners();
  }

  Future<void> hideTargetFrame() async {
    if (!Platform.isWindows) return;
    final wasActive = _targetFrameActive;
    _targetFrameActive = false;
    _stopFrameWatch();
    await _native.hideTargetFrame();
    stopScanning();
    notifyListeners();
    if (wasActive) onSessionEnded?.call();
  }

  // The frame is a native window with its own X button. Nothing tells us when it is closed there, so while
  // it is shown we ask twice a second; the app's buttons then follow the real state of the frame.
  Timer? _frameWatch;

  void _startFrameWatch() {
    _frameWatch?.cancel();
    _frameWatch = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      if (!_targetFrameActive) return;
      if (!await _native.isTargetFrameVisible()) _frameClosedNatively();
    });
  }

  void _stopFrameWatch() {
    _frameWatch?.cancel();
    _frameWatch = null;
  }

  /// The user closed the frame with its X: stop scanning, update every button and finish the OCR record.
  void _frameClosedNatively() {
    if (!_targetFrameActive) return;
    _targetFrameActive = false;
    _stopFrameWatch();
    stopScanning();
    _status = 'Đã đóng khung OCR';
    notifyListeners();
    onSessionEnded?.call();
  }

  String _ocrLanguage = 'en-US';
  TranslationDirection _direction = TranslationDirection.enToVi;

  // Client area coordinates inside the Flutter window
  double _clientX = 0;
  double _clientY = 0;
  double _clientW = 400;
  double _clientH = 300;
  double _scale = 1.0;

  final List<OcrLogItem> _items = [];
  List<Map<String, String>> _availableOcrLanguages = [];
  String _status = 'Chưa quét (Nhấn "BẮT ĐẦU QUÉT" khi đã căn chỉnh khung)';

  bool get isScanning => _isScanning;
  bool get isProcessing => _isProcessing;
  Duration get interval => _interval;
  String get ocrLanguage => _ocrLanguage;
  TranslationDirection get direction => _direction;
  List<OcrLogItem> get items => List.unmodifiable(_items);
  List<Map<String, String>> get availableOcrLanguages => _availableOcrLanguages;
  String get status => _status;
  String? get currentLogFilePath => _logWriter.filePath;

  double get clientX => _clientX;
  double get clientY => _clientY;
  double get clientW => _clientW;
  double get clientH => _clientH;

  /// Loads available Windows OCR languages.
  Future<void> initLanguages() async {
    _availableOcrLanguages = await _native.getAvailableLanguages();
    if (_availableOcrLanguages.isNotEmpty &&
        !_availableOcrLanguages.any((l) => l['tag'] == _ocrLanguage)) {
      _ocrLanguage = _availableOcrLanguages.first['tag'] ?? 'en-US';
    }
    notifyListeners();
  }

  void updateClientRegion({
    required double x,
    required double y,
    required double width,
    required double height,
    required double scale,
  }) {
    _clientX = x;
    _clientY = y;
    _clientW = width;
    _clientH = height;
    _scale = scale;
  }

  void setDirection(TranslationDirection dir) {
    _direction = dir;
    notifyListeners();
  }

  void setOcrLanguage(String langTag) {
    _ocrLanguage = langTag;
    notifyListeners();
  }

  void setInterval(Duration newInterval) {
    _interval = newInterval;
    if (_isScanning) {
      _stopTimer();
      _startTimer();
    }
    notifyListeners();
  }

  void startScanning() {
    if (_isScanning) return;
    _isScanning = true;
    _status = 'Đang quét ô chat...';
    _startTimer();
    notifyListeners();
  }

  void stopScanning() {
    if (!_isScanning) return;
    _isScanning = false;
    _stopTimer();
    _status = 'Đã tạm dừng';
    notifyListeners();
  }

  void toggleScanning() {
    if (_isScanning) {
      stopScanning();
    } else {
      startScanning();
    }
  }

  void clearLogs() {
    _items.clear();
    _deduplicator.reset();
    _logWriter.resetSession();
    _status = _isScanning ? 'Đang quét ô chat...' : 'Đã xoá lịch sử';
    notifyListeners();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) => _performScanCycle());
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _performScanCycle() async {
    if (!_isScanning || _isProcessing) return;

    // 1. Kiểm tra trạng thái khung ngắm độc lập native
    if (_targetFrameActive) {
      final isNativeVisible = await _native.isTargetFrameVisible();
      if (!isNativeVisible) {
        _frameClosedNatively();
        return;
      }

      final isNativeScanning = await _native.isTargetFrameScanning();
      if (!isNativeScanning) {
        _status = 'Khung OCR đang tạm dừng. Bấm [▶ BẮT ĐẦU] trên khung để quét.';
        notifyListeners();
        return;
      }
    }

    _isProcessing = true;
    try {
      Map<String, dynamic>? ocrRes;

      // 2. Chụp và nhận diện
      if (_targetFrameActive) {
        final frameRect = await _native.getTargetFrameRect();
        if (frameRect != null && frameRect['width']! > 20 && frameRect['height']! > 20) {
          ocrRes = await _native.captureAndOcrAbsolute(
            x: frameRect['x']!,
            y: frameRect['y']!,
            width: frameRect['width']!,
            height: frameRect['height']!,
            language: _ocrLanguage,
          );
        }
      } else {
        if (_clientW <= 20 || _clientH <= 20) return;
        ocrRes = await _native.captureAndOcr(
          clientX: _clientX,
          clientY: _clientY,
          clientW: _clientW,
          clientH: _clientH,
          scale: _scale,
          language: _ocrLanguage,
        );
      }

      if (ocrRes == null || ocrRes['success'] != true) {
        final err = ocrRes?['error']?.toString() ?? 'Lỗi không xác định';
        _status = err;
        notifyListeners();
        return;
      }

      final rawText = ocrRes['text']?.toString() ?? '';

      // BẢO VỆ CHỐNG TỰ QUÉT GIAO DIỆN APP CHÍNH
      if (_isInternalAppText(rawText)) {
        _status = 'Vui lòng kéo khung sang vùng Zoom/Teams/tài liệu cần dịch.';
        notifyListeners();
        return;
      }

      final newSegment = _deduplicator.extractNewText(rawText);

      // Chỉ phát bản dịch khi phát hiện nội dung mới thực sự!
      if (newSegment != null && newSegment.trim().isNotEmpty) {
        if (_isInternalAppText(newSegment)) return;

        final now = DateTime.now();
        final logItem = OcrLogItem(
          timestamp: now,
          original: newSegment,
          translated: 'Đang dịch...',
          isTranslating: true,
        );

        _items.add(logItem);
        _status = 'Đã phát hiện văn bản mới, đang dịch...';
        // show the original right away; the translation follows as soon as it is ready
        final handle = onOcrDetected?.call(logItem.original);
        notifyListeners();

        // Translate asynchronously
        _translateAndRecord(logItem, handle);
      } else {
        _status = 'Đang quét (không có chữ mới)...';
        notifyListeners();
      }
    } catch (e) {
      _status = 'Lỗi: $e';
      notifyListeners();
    } finally {
      _isProcessing = false;
    }
  }

  static bool _isInternalAppText(String text) {
    final lower = text.toLowerCase();
    return lower.contains('bắt đầu dịch') ||
        lower.contains('bài giảng') ||
        lower.contains('họp online') ||
        lower.contains('đeo tai nghe') ||
        lower.contains('đang quét ocr') ||
        lower.contains('khung quét ocr') ||
        lower.contains('vùng quét ocr') ||
        lower.contains('live translation') ||
        lower.contains('phụ đề nổi') ||
        lower.contains('sẵn sàng') ||
        lower.contains('zoom / teams / youtube');
  }

  Future<void> _translateAndRecord(OcrLogItem item, [Object? handle]) async {
    try {
      final translated = await translator(item.original, _direction.from, _direction.to);
      item.translated = translated.isNotEmpty ? translated : item.original;
      // Đẩy bản dịch trực tiếp vào luồng chính của Main App để hiển thị và tóm tắt
      onOcrSentence?.call(item.original, item.translated);
      onOcrTranslated?.call(handle, item.translated);
    } catch (e) {
      item.translated = '[Lỗi dịch: $e]';
      onOcrTranslated?.call(handle, item.translated);
    } finally {
      item.isTranslating = false;
      _status = 'Đang quét ô chat...';
      notifyListeners();

      // Append to file asynchronously
      if (writeLog) {
        await _logWriter.appendLog(
          timestamp: item.timestamp,
          original: item.original,
          translated: item.translated,
        );
      }
    }
  }

  @override
  void dispose() {
    _stopTimer();
    _stopFrameWatch();
    super.dispose();
  }
}
