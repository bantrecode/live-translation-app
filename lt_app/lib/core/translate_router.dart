import 'dart:io';

import 'local_ai.dart';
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
    MobileTranslator? mobileTranslator,
  }) : mobile = mobileTranslator ?? AndroidMlKitTranslator();

  final LocalAi local;
  final TextTranslator online;
  final MobileTranslator mobile;
  final bool Function() isOnline;
  final void Function()? onOnlineFailure;
  final Duration cooldown;

  static bool _alwaysOnline() => true;

  /// Which engine produced the most recent translation: 'online' or 'local' or 'mlkit'.
  String lastEngine = 'online';

  bool get hasOfflineCapability =>
      (Platform.isWindows && local.translator.available) ||
      (Platform.isAndroid && mobile.isAvailable);

  Future<String> translate(String text, String from, String to, {bool offlineOnly = false}) async {
    // 1. Luôn luôn ưu tiên gọi Google Translate Trực tuyến khi thiết bị có kết nối mạng (WiFi / 4G)
    if (!offlineOnly) {
      try {
        final r = await online(text, from, to);
        lastEngine = 'online';
        return r;
      } catch (e) {
        // Chỉ khi thực sự mất kết nối hoặc Google Translate lỗi thì mới dự phòng xuống offline
        if (!hasOfflineCapability) rethrow;
        onOnlineFailure?.call();
      }
    }

    // 2. Chế độ ngoại tuyến (Offline fallback): Chỉ kích hoạt khi mất mạng hoặc người dùng ép Offline
    // Trên Android: Sử dụng Google ML Kit On-Device Translation
    if (Platform.isAndroid && mobile.isAvailable) {
      try {
        final res = await mobile.translate(text, from, to);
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
