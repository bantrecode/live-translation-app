import 'local_ai.dart';

typedef TextTranslator = Future<String> Function(String text, String from, String to);

/// Translation with "online first" priority: Google when the device has internet, otherwise the offline
/// envit5 model. [isOnline] is the network verdict of this device (see NetworkStatus): while it says
/// offline the router goes straight to the local model, so a dead connection never adds a timeout to
/// each sentence. [onOnlineFailure] lets the network check react when a request fails anyway, and a short
/// cooldown covers failures that are not connectivity (Google rate limiting).
class TranslateRouter {
  TranslateRouter(
    this.local,
    this.online, {
    this.isOnline = _alwaysOnline,
    this.onOnlineFailure,
    this.cooldown = const Duration(seconds: 20),
  });
  final LocalAi local;
  final TextTranslator online;
  final bool Function() isOnline;
  final void Function()? onOnlineFailure;
  final Duration cooldown;

  static bool _alwaysOnline() => true;

  DateTime? _coolUntil;

  /// Which engine produced the most recent translation: 'online' or 'local'.
  String lastEngine = 'online';

  bool get _onlineUsable => isOnline() && (_coolUntil == null || DateTime.now().isAfter(_coolUntil!));

  Future<String> translate(String text, String from, String to, {bool offlineOnly = false}) async {
    if (!offlineOnly && _onlineUsable) {
      try {
        final r = await online(text, from, to);
        lastEngine = 'online';
        return r;
      } catch (e) {
        if (!local.translator.available) rethrow;
        _coolUntil = DateTime.now().add(cooldown);
        onOnlineFailure?.call();
      }
    }
    if (!local.translator.available) {
      throw Exception(offlineOnly
          ? 'Chế độ offline cần bộ dịch envit5 (chưa có)'
          : (isOnline() ? 'Dịch lỗi và chưa có bộ dịch offline' : 'Không có mạng và chưa có bộ dịch offline'));
    }
    final r = await local.translator.translate(text, from, to);
    lastEngine = 'local';
    return r;
  }
}
