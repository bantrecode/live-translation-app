import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Used only when Google's model list cannot be fetched (no network, key problem).
const geminiFallbackModels = ['gemini-flash-lite-latest', 'gemini-flash-latest'];

/// Setting value meaning "pick the best model from Google's current list".
const geminiAuto = 'auto';

/// Text-capable Gemini models ordered best-first for this app: fast and cheap (flash-lite, then flash,
/// then pro), stable "-latest" aliases ahead of pinned versions, newer versions ahead of older ones,
/// previews last. Speech/image/embedding/live variants are dropped.
List<String> rankGeminiModels(Iterable<String> names) {
  final unusable = RegExp(r'tts|image|embedding|live|audio|robotics|computer|native|omni|vision|learnlm|aqa');
  double score(String n) {
    var tier = n.contains('flash-lite') ? 300.0 : (n.contains('flash') ? 200.0 : 100.0);
    if (n.endsWith('-latest')) tier += 50;
    if (n.contains('preview') || n.contains('exp')) tier -= 40;
    final v = RegExp(r'gemini-(\d+(?:\.\d+)?)').firstMatch(n);
    return tier + (v == null ? 0 : double.parse(v[1]!));
  }

  final list = names.where((n) => n.startsWith('gemini-') && !unusable.hasMatch(n)).toSet().toList();
  list.sort((a, b) => score(b).compareTo(score(a)));
  return list;
}

/// Asks Google which models this key can use for generateContent (names without the "models/" prefix).
Future<List<String>> fetchGeminiModels(String key) async {
  final names = <String>[];
  String? token;
  for (var page = 0; page < 5; page++) {
    final uri = Uri.https('generativelanguage.googleapis.com', '/v1beta/models',
        {'pageSize': '200', 'pageToken': ?token});
    final res = await http.get(uri, headers: {'x-goog-api-key': key}).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw GeminiException(res.statusCode, 'Không lấy được danh sách mô hình');
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    for (final m in (data['models'] as List? ?? const [])) {
      final methods = (m['supportedGenerationMethods'] as List? ?? const []).cast<String>();
      if (methods.contains('generateContent')) names.add((m['name'] as String).replaceFirst('models/', ''));
    }
    token = data['nextPageToken'] as String?;
    if (token == null) break;
  }
  return names;
}

/// The live model list from Google, cached for a few hours. Models are retired without notice, so the
/// app asks Google instead of relying on hard-coded names.
class GeminiModels {
  static List<String>? _ranked;
  static String? _forKey;
  static DateTime? _at;

  /// Model that answered the most recent request (for display).
  static String lastUsed = '';

  static Future<List<String>> ranked(String key, {bool refresh = false}) async {
    final fresh = _ranked != null && _forKey == key && DateTime.now().difference(_at!) < const Duration(hours: 6);
    if (fresh && !refresh) return _ranked!;
    try {
      final r = rankGeminiModels(await fetchGeminiModels(key));
      if (r.isNotEmpty) {
        _ranked = r;
        _forKey = key;
        _at = DateTime.now();
        return r;
      }
    } catch (_) {}
    return _ranked ?? geminiFallbackModels;
  }
}

class GeminiException implements Exception {
  GeminiException(this.code, this.message);
  final int code;
  final String message;
  @override
  String toString() => 'Gemini $code: $message';
}

/// One generateContent call. Throws [GeminiException] on a non-200 answer.
Future<String> _call(String key, String model, String prompt,
    {String? system, Map<String, dynamic>? schema, int? maxTokens, Duration timeout = const Duration(seconds: 120)}) async {
  final res = await http
      .post(
        Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent'),
        headers: {'x-goog-api-key': key, 'content-type': 'application/json'},
        body: jsonEncode({
          if (system != null)
            'system_instruction': {
              'parts': [
                {'text': system}
              ]
            },
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': prompt}
              ]
            }
          ],
          'generationConfig': {
            'temperature': 0.2,
            'maxOutputTokens': ?maxTokens,
            if (schema != null) 'responseMimeType': 'application/json',
            'responseSchema': ?schema,
          },
        }),
      )
      .timeout(timeout);
  if (res.statusCode != 200) {
    String msg = res.body;
    try {
      msg = jsonDecode(utf8.decode(res.bodyBytes))['error']['message'] as String;
    } catch (_) {}
    throw GeminiException(res.statusCode, msg);
  }
  final parts = jsonDecode(utf8.decode(res.bodyBytes))['candidates'][0]['content']['parts'] as List;
  return parts.map((p) => p['text'] ?? '').join();
}

/// Calls Gemini with the chosen model ([preferred], or [geminiAuto] for the best one in Google's current
/// list) and falls through the next-best models when one is retired (404), rate limited (429), failing
/// (5xx) or too slow. If models turn out to be gone, the list is re-fetched from Google once and
/// tried again. Other errors (bad key, bad request) are raised at once.
Future<String> geminiGenerate(String key, String preferred, String prompt,
    {String? system, Map<String, dynamic>? schema, int? maxTokens, Duration? timeout}) async {
  final auto = preferred.isEmpty || preferred == geminiAuto;
  var refreshed = false;
  while (true) {
    final ranked = await GeminiModels.ranked(key, refresh: refreshed);
    final models = [if (!auto) preferred, ...ranked.where((m) => m != preferred).take(auto ? 4 : 3)];
    GeminiException? last;
    var sawGone = false;
    for (final m in models) {
      try {
        final out = await _call(key, m, prompt,
            system: system, schema: schema, maxTokens: maxTokens, timeout: timeout ?? const Duration(seconds: 120));
        GeminiModels.lastUsed = m;
        return out;
      } on GeminiException catch (e) {
        if (e.code != 404 && e.code != 429 && e.code < 500) rethrow;
        if (e.code == 404) sawGone = true;
        last = e;
      } on TimeoutException {
        last = GeminiException(408, 'Gemini phản hồi quá chậm ($m)');
      }
    }
    if (sawGone && !refreshed) {
      refreshed = true;
      continue;
    }
    throw last!;
  }
}

/// A recognised line to improve.
class RefineItem {
  RefineItem(this.id, this.original, this.draft, {this.source = 'sys'});
  final int id;
  final String original, draft;
  final String source; // 'sys' = English talk -> Vietnamese; 'mic' = Vietnamese talk -> English
}

class RefineResult {
  RefineResult(this.original, this.translation);
  final String original, translation;
}

/// Asks Gemini to correct recognition errors (Vietnamese/English) using surrounding context and to give
/// a clear, natural translation. Runs in the background without blocking the live transcription.
Future<Map<int, RefineResult>> refineLines(String key, String model, List<RefineItem> items, {String glossary = ''}) async {
  final prompt = StringBuffer()
    ..writeln('Below are consecutive dialogue lines of an automatic bilingual meeting transcript (English and Vietnamese). '
        'Speech recognition and machine translation may contain typos or rough phrasing. '
        'For lines spoken by Partner (sys, English): (1) fix speech recognition errors in the original English using context; (2) provide a fluent, natural Vietnamese translation. '
        'For lines spoken by Me (mic, Vietnamese): (1) fix speech recognition errors, diacritics, or misheard words in the original Vietnamese using context; (2) provide a fluent, natural English translation. '
        'Preserve the original meaning, do not hallucinate, and keep all line ids.');
  if (glossary.trim().isNotEmpty) {
    prompt.writeln('Preferred spellings/glossary (wrong=right):\n${glossary.trim()}');
  }
  prompt
    ..writeln('Lines (JSON):')
    ..writeln(jsonEncode([
      for (final i in items) {
        'id': i.id,
        'speaker': i.source == 'mic' ? 'me_vietnamese' : 'partner_english',
        'original': i.original,
        'rough_translation': i.draft,
      }
    ]));
  final text = await geminiGenerate(
    key,
    model,
    prompt.toString(),
    schema: {
      'type': 'ARRAY',
      'items': {
        'type': 'OBJECT',
        'properties': {
          'id': {'type': 'INTEGER'},
          'original': {'type': 'STRING'},
          'translation': {'type': 'STRING'},
        },
        'required': ['id', 'original', 'translation'],
      },
    },
  );
  final out = <int, RefineResult>{};
  for (final r in jsonDecode(text) as List) {
    final orig = (r['original'] as String? ?? r['english'] as String? ?? '').trim();
    final trans = (r['translation'] as String? ?? r['vietnamese'] as String? ?? '').trim();
    if (orig.isNotEmpty && trans.isNotEmpty) out[r['id'] as int] = RefineResult(orig, trans);
  }
  return out;
}
