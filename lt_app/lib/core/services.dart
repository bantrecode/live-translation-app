import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';

/// Free Google Translate "gtx" endpoint.
Future<String> translate(String text, String from, String to) async {
  if (text.isEmpty) return '';
  final uri = Uri.https('translate.googleapis.com', '/translate_a/single',
      {'client': 'gtx', 'sl': from, 'tl': to, 'dt': 't', 'q': text});
  final res = await http.get(uri).timeout(const Duration(seconds: 15));
  if (res.statusCode != 200) throw Exception('Translate ${res.statusCode}');
  final parts = jsonDecode(utf8.decode(res.bodyBytes))[0] as List;
  return parts.map((p) => p[0] as String? ?? '').join();
}

class Settings {
  Settings(this._p);
  final SharedPreferences _p;

  static Future<Settings> load() async => Settings(await SharedPreferences.getInstance());

  /// Whisper model for English speech (the other side).
  String get englishModel => _p.getString('englishModel') ?? 'small.en';
  String get geminiKey => _p.getString('geminiKey') ?? '';
  String get anthropicKey => _p.getString('anthropicKey') ?? '';
  double get speechRms => _p.getDouble('speechRms') ?? 250;
  bool get lectureMode => _p.getBool('lectureMode') ?? true;
  /// Wearing headphones: the microphone cannot hear the speakers, so no echo filtering is needed.
  bool get headphones => _p.getBool('headphones') ?? false;
  double get fontSize => _p.getDouble('fontSize') ?? 20;
  bool get showOriginal => _p.getBool('showOriginal') ?? true;

  Future<void> set(String key, Object value) async {
    if (value is String) await _p.setString(key, value);
    if (value is double) await _p.setDouble(key, value);
    if (value is bool) await _p.setBool(key, value);
  }
}

const _summaryPrompt = 'Bạn là trợ lý tóm tắt cuộc họp/bài giảng. Đầu vào là bản ghi hội thoại song ngữ Anh/Việt, '
    'mỗi dòng có người nói (Tôi / Đối tác). Bản ghi do máy nhận diện giọng nói tạo ra nên có thể sai từ, '
    'nhất là với giọng Anh-Ấn; hãy suy luận theo ngữ cảnh. Hãy trả lời bằng tiếng Việt, theo cấu trúc:\n'
    '## Các ý chính\n## Quyết định quan trọng\n## Việc cần làm (Action Items)\n'
    'Mỗi action item nêu rõ người phụ trách và thời hạn nếu có. Không bịa thông tin không có trong bản ghi.';

Future<String> summarize(Settings s, String transcript) async {
  if (transcript.trim().isEmpty) throw Exception('Chưa có nội dung để tóm tắt');
  if (s.geminiKey.isNotEmpty) {
    final res = await http.post(
      Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent'),
      headers: {'x-goog-api-key': s.geminiKey, 'content-type': 'application/json'},
      body: jsonEncode({
        'system_instruction': {
          'parts': [
            {'text': _summaryPrompt}
          ]
        },
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': transcript}
            ]
          }
        ],
      }),
    );
    if (res.statusCode != 200) throw Exception('Gemini ${res.statusCode}: ${res.body}');
    final parts = jsonDecode(utf8.decode(res.bodyBytes))['candidates'][0]['content']['parts'] as List;
    return parts.map((p) => p['text'] ?? '').join();
  }
  if (s.anthropicKey.isNotEmpty) {
    final res = await http.post(
      Uri.parse('https://api.anthropic.com/v1/messages'),
      headers: {'x-api-key': s.anthropicKey, 'anthropic-version': '2023-06-01', 'content-type': 'application/json'},
      body: jsonEncode({
        'model': 'claude-sonnet-5-5',
        'max_tokens': 2000,
        'system': _summaryPrompt,
        'messages': [
          {'role': 'user', 'content': transcript}
        ],
      }),
    );
    if (res.statusCode != 200) throw Exception('Claude ${res.statusCode}: ${res.body}');
    final content = jsonDecode(utf8.decode(res.bodyBytes))['content'] as List;
    return content.where((b) => b['type'] == 'text').map((b) => b['text']).join();
  }
  throw Exception('Cần Gemini API key (miễn phí) hoặc Anthropic key trong tab Cài đặt');
}

class Line {
  Line(this.seconds, this.source, this.original);
  final double seconds;
  final String source, original;

  /// Filled in after the text is shown, so the original appears as soon as it is recognised.
  String? translated;
}

String transcriptText(List<Line> lines) => lines.map((l) {
      final s = sources[l.source]!;
      return '[${stamp(l.seconds)}] ${s.label} (${s.from.toUpperCase()}): ${l.original}\n'
          '[${stamp(l.seconds)}] ${s.label} (${s.to.toUpperCase()}): ${l.translated}\n';
    }).join('\n');
