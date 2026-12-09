import 'dart:async';
import 'dart:convert';

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// One shared client for every request: the HTTPS connection (TLS handshake included) is reused,
/// which removes roughly 150-400 ms from every sentence compared with opening a new socket each time.
/// Idle sockets are dropped after 3 s: mobile networks silently kill idle connections, and reusing such a
/// dead socket makes the next request hang until its timeout.
http.Client _client = _newClient();

http.Client _newClient() => IOClient(HttpClient()
  ..idleTimeout = const Duration(seconds: 3)
  ..connectionTimeout = const Duration(seconds: 4));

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
  }).whenComplete(() {
    // braces matter: `=> _inflight.remove(key)` would return that very future, and whenComplete would then wait
    // for itself for ever, so no first translation of a text would ever complete (only its cached retry did)
    _inflight.remove(key);
  });
}

Future<String> _fetch(String text, String from, String to) async {
  final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
    'client': 'gtx',
    'sl': from,
    'tl': to,
    'dt': 't',
    'q': text,
  });
  // A hung/dead connection is abandoned after 3 s and the request is repeated on a brand-new socket.
  http.Response? res;
  Object? lastError;
  for (var attempt = 0; attempt < 3 && res == null; attempt++) {
    try {
      final r = await _client.get(uri, headers: _headers).timeout(Duration(seconds: attempt == 0 ? 3 : 5));
      if (r.statusCode == 429 || r.statusCode >= 500) {
        lastError = Exception('Google Translate HTTP ${r.statusCode}');
        await Future<void>.delayed(const Duration(milliseconds: 250));
      } else {
        res = r;
      }
    } catch (e) {
      lastError = e;
      _client.close();
      _client = _newClient(); // drop every pooled socket, they may all be dead
    }
  }
  if (res == null) throw lastError ?? Exception('Google Translate không phản hồi');
  if (res.statusCode != 200) throw Exception('Google Translate HTTP ${res.statusCode}');
  final parts = jsonDecode(utf8.decode(res.bodyBytes))[0] as List;
  return parts.map((p) => p[0] as String? ?? '').join();
}
