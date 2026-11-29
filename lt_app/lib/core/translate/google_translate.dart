import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// One shared client for every request: the HTTPS connection (TLS handshake included) is reused,
/// which removes roughly 150-400 ms from every sentence compared with opening a new socket each time.
final http.Client _client = http.Client();

const _headers = {
  'User-Agent':
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
  'Accept': '*/*',
  'Connection': 'keep-alive',
};

/// Small LRU cache: the same text is translated more than once when a live draft is later replaced by the
/// final recognition, and repeated phrases ("Thank you", "Okay") are common in meetings.
class _TranslationCache {
  _TranslationCache(this.capacity);
  final int capacity;
  final _map = <String, String>{}; // insertion-ordered

  String? get(String key) {
    final v = _map.remove(key);
    if (v != null) _map[key] = v;
    return v;
  }

  void put(String key, String value) {
    _map.remove(key);
    _map[key] = value;
    if (_map.length > capacity) _map.remove(_map.keys.first);
  }
}

final _cache = _TranslationCache(400);
final _inflight = <String, Future<String>>{};

/// Free Google Translate "gtx" endpoint. Results are cached and identical concurrent requests are merged.
Future<String> translate(String text, String from, String to) {
  final clean = text.trim();
  if (clean.isEmpty) return Future.value('');
  final key = '$from>$to|$clean';
  final hit = _cache.get(key);
  if (hit != null) return Future.value(hit);
  return _inflight[key] ??= _fetch(clean, from, to).then((r) {
    _cache.put(key, r);
    return r;
  }).whenComplete(() => _inflight.remove(key));
}

Future<String> _fetch(String text, String from, String to) async {
  final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
    'client': 'gtx',
    'sl': from,
    'tl': to,
    'dt': 't',
    'q': text,
  });
  var res = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 4));
  if (res.statusCode == 429 || res.statusCode >= 500) {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    res = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 4));
  }
  if (res.statusCode != 200) throw Exception('Google Translate HTTP ${res.statusCode}');
  final parts = jsonDecode(utf8.decode(res.bodyBytes))[0] as List;
  return parts.map((p) => p[0] as String? ?? '').join();
}
