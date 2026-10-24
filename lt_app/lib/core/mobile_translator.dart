import 'dart:io';

import 'package:flutter/services.dart';

/// Offline translator interface for mobile / desktop
abstract class MobileTranslator {
  bool get isAvailable;
  Future<String> translate(String text, String from, String to);
  Future<void> ensureModel(String from, String to);
}

/// Android Google ML Kit On-Device Translation Channel
/// Bridges to Native Android Google ML Kit On-Device Translation
class AndroidMlKitTranslator implements MobileTranslator {
  static const _channel = MethodChannel('lt/mlkit_translation');
  bool _supported = false;

  AndroidMlKitTranslator() {
    _supported = Platform.isAndroid;
  }

  @override
  bool get isAvailable => _supported;

  @override
  Future<void> ensureModel(String from, String to) async {
    if (!isAvailable) return;
    try {
      await _channel.invokeMethod('downloadModelIfNeeded', {'from': from, 'to': to});
    } catch (_) {}
  }

  @override
  Future<String> translate(String text, String from, String to) async {
    if (!isAvailable) throw Exception('ML Kit Translation chỉ hỗ trợ trên Android');
    final res = await _channel.invokeMethod<String>('translate', {
      'text': text,
      'from': from,
      'to': to,
    });
    return res ?? text;
  }
}

