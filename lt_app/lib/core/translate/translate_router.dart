import 'dart:async';
import 'dart:io';


import '../ai/local_ai.dart';
import 'mobile_translator.dart';

typedef TextTranslator = Future<String> Function(String text, String from, String to);

/// Translation with "online first" priority:
/// 1. Online: Google Translate API (gtx) khi có kết nối internet.
/// 2. Offline:
///    - Windows: Bộ dịch envit5 (CTranslate2 int8, lt_translator.exe).
///    - Android: Google ML Kit Translation On-Device (mô hình ~30MB).
///
/// Tự động chuyển đổi dựa trên tín hiệu NetworkStatus mà không gây timeout hay block UI.
class TranslateRouter {
  TranslateRouter(
    this.local,
    this.online, {
    this.isOnline = _alwaysOnline,
    this.onOnlineFailure,
    this.cooldown = const Duration(seconds: 20),
    this.hedgeAfter = const Duration(milliseconds: 900),
    MobileTranslator? mobileTranslator,
  }) : mobile = mobileTranslator ?? AndroidMlKitTranslator();

  final LocalAi local;
  final TextTranslator online;
  final MobileTranslator mobile;
  final bool Function() isOnline;
  final void Function()? onOnlineFailure;
  final Duration cooldown;
  final Duration hedgeAfter;

  static bool _alwaysOnline() => true;

  DateTime? _blockedUntil;
  var _failureCount = 0;

  /// Online just failed: skip it for [cooldown] and let the network monitor re-check.
  void _markFailure() {
    _failureCount++;
    _blockedUntil = DateTime.now().add(cooldown);
    onOnlineFailure?.call();
  }

  /// Which engine produced the most recent translation: 'online' or 'local' or 'mlkit'.
  String lastEngine = 'online';

  bool get hasOfflineCapability =>
      (Platform.isWindows && local.translator.available) ||
      (Platform.isAndroid && mobile.isAvailable);

  /// Google normally answers in ~0.3 s. If it has not answered after [hedgeAfter] and a local translator
  /// exists, the local one is started too and whichever finishes first wins, so one slow request never
  /// stalls a sentence for several seconds.
  Future<String> _onlineOrHedge(String text, String from, String to) {
    final onlineF = online(text, from, to).then((r) {
      lastEngine = 'online';
      _blockedUntil = null;
      return r;
    });
    if (!hasOfflineCapability || !Platform.isWindows || !local.translator.available) return onlineF;
    final done = Completer<String>();
    var failures = 0;
    var localStarted = false;
    void fail(Object e, StackTrace st) {
      if (++failures == 2 && !done.isCompleted) done.completeError(e, st);
    }

    void startLocal() {
      if (localStarted || done.isCompleted) return;
      localStarted = true;
      local.translator.translate(text, from, to).then((r) {
        if (!done.isCompleted) {
          lastEngine = 'local';
          done.complete(r);
        }
      }, onError: fail);
    }

    onlineF.then((r) {
      if (!done.isCompleted) done.complete(r);
    }, onError: (Object e, StackTrace st) {
      _markFailure();
      fail(e, st);
      startLocal(); // online failed outright: do not wait for the hedge timer
    });
    Future<void>.delayed(hedgeAfter).then((_) => startLocal());
    return done.future;
  }

  Future<String> translate(String text, String from, String to, {bool offlineOnly = false}) async {
    // 1. Luôn luôn ưu tiên gọi Google Translate Trực tuyến khi thiết bị có kết nối mạng (WiFi / 4G)
    // Không có mạng, hoặc online vừa lỗi (đang trong thời gian chờ): đi thẳng xuống offline, không đợi timeout.
    final cooling = _blockedUntil != null && DateTime.now().isBefore(_blockedUntil!);
    final tryOnline = !offlineOnly && (!hasOfflineCapability || (isOnline() && !cooling));
    if (tryOnline) {
      final failuresBefore = _failureCount;
      try {
        return await _onlineOrHedge(text, from, to);
      } catch (e) {
        // Chỉ khi thực sự mất kết nối hoặc Google Translate lỗi thì mới dự phòng xuống offline
        if (!hasOfflineCapability) rethrow;
        if (_failureCount == failuresBefore) _markFailure();
      }
    }

    // 2. Chế độ ngoại tuyến (Offline fallback): Chỉ kích hoạt khi mất mạng hoặc người dùng ép Offline
    // Trên Android: Sử dụng Google ML Kit On-Device Translation
    if (Platform.isAndroid && mobile.isAvailable) {
      try {
        // ML Kit waits for its language model to download: never let one sentence hang on it
        final res = await mobile.translate(text, from, to).timeout(const Duration(seconds: 8));
        lastEngine = 'mlkit';
        return res;
      } catch (_) {}
    }

    // Trên Windows: Sử dụng bộ dịch EnViT5 CTranslate2
    if (local.translator.available) {
      try {
        final r = await local.translator.translate(text, from, to);
        lastEngine = 'local';
        return r;
      } catch (_) {}
    }

    throw Exception(offlineOnly
        ? 'Chế độ offline cần bộ dịch envit5 (Windows) hoặc ML Kit (Android)'
        : 'Không có kết nối mạng và chưa tải bộ dịch offline');
  }
}
