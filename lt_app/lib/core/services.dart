import 'dart:convert';

import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';

/// Free Google Translate "gtx" endpoint.
Future<String> translate(String text, String from, String to) async {
  if (text.isEmpty) return '';
  final uri = Uri.https('translate.googleapis.com', '/translate_a/single',
      {'client': 'gtx', 'sl': from, 'tl': to, 'dt': 't', 'q': text});
  var res = await http.get(uri).timeout(const Duration(seconds: 15));
  if (res.statusCode == 429 || res.statusCode >= 500) {
    // transient rate limit: one retry
    await Future<void>.delayed(const Duration(milliseconds: 700));
    res = await http.get(uri).timeout(const Duration(seconds: 15));
  }
  if (res.statusCode != 200) throw Exception('Translate ${res.statusCode}');
  final parts = jsonDecode(utf8.decode(res.bodyBytes))[0] as List;
  return parts.map((p) => p[0] as String? ?? '').join();
}

/// Collapses runaway repetition ("bắt đầu bóng, bắt đầu bóng, ...") that Whisper produces on noise:
/// any 1-4 word phrase repeated 3+ times in a row is kept once.
String collapseRepeats(String text) {
  var words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final letters = RegExp(r'[^\p{L}\p{N}]', unicode: true);
  String key(String w) => w.toLowerCase().replaceAll(letters, '');
  for (var n = 1; n <= 4; n++) {
    final out = <String>[];
    var i = 0;
    while (i < words.length) {
      var repeats = 1;
      if (i + n <= words.length) {
        bool same(int a, int b) {
          for (var k = 0; k < n; k++) {
            if (key(words[a + k]) != key(words[b + k])) return false;
          }
          return true;
        }

        while (i + (repeats + 1) * n <= words.length && same(i, i + repeats * n)) {
          repeats++;
        }
      }
      if (repeats >= 3) {
        out.addAll(words.sublist(i, i + n));
        i += repeats * n;
      } else {
        out.add(words[i]);
        i++;
      }
    }
    words = out;
  }
  return words.join(' ');
}

class Settings extends ChangeNotifier {
  Settings(this._p);
  final SharedPreferences _p;

  static Future<Settings> load() async => Settings(await SharedPreferences.getInstance());

  /// Whisper model for English speech (the other side).
  String get englishModel => _p.getString('englishModel') ?? 'distil-large-v3.5';
  String get geminiKey => _p.getString('geminiKey') ?? '';
  String get anthropicKey => _p.getString('anthropicKey') ?? '';
  double get speechRms => _p.getDouble('speechRms') ?? 250;
  bool get lectureMode => _p.getBool('lectureMode') ?? true;

  /// Current activity; falls back to the older study/meeting switch for existing installs.
  Mode get mode {
    final v = _p.getString('mode');
    for (final m in Mode.values) {
      if (m.name == v) return m;
    }
    return lectureMode ? Mode.study : Mode.meeting;
  }

  /// Minimum loudness (int16 RMS) of microphone speech. Lower than the system-audio value because a
  /// laptop microphone hears people from a distance, much quieter than digital audio.
  double get micRms => _p.getDouble('micRms') ?? 50;

  /// Software gain multiplier for microphone input (1.0 = raw, 1.5x, 2.0x, 3.0x).
  double get micGain => _p.getDouble('micGain') ?? 2.0;
  set micGain(double v) => set('micGain', v);
  /// Wearing headphones: the microphone cannot hear the speakers, so no echo filtering is needed.
  bool get headphones => _p.getBool('headphones') ?? false;
  /// Low-latency response: cuts segments after ~0.45s of silence instead of 1.0s, translating almost immediately.
  bool get fastResponse => _p.getBool('fastResponse') ?? true;
  /// Merges short adjacent fragments of the same speaker into one coherent sentence before translating.
  bool get stitchSentences => _p.getBool('stitchSentences') ?? true;
  /// Lines of `wrong=right` used to fix words Whisper keeps mishearing (names, jargon).
  String get glossary => _p.getString('glossary') ?? '';
  /// Gemini model for summaries and refinement. The -latest alias survives model retirements.
  String get geminiModel => _p.getString('geminiModel') ?? 'auto';
  /// Background pass that corrects recognition errors and polishes the translation with Gemini.
  bool get refine => _p.getBool('refine') ?? true;
  /// Offline mode: never call Google/Gemini/Claude; use the models on this computer only.
  bool get offlineMode => _p.getBool('offlineMode') ?? false;

  /// Local AI provider: 'builtin' (bundled llama.cpp + GGUF) or 'custom' (Ollama / LM Studio / local server).
  String get localAiProvider => _p.getString('localAiProvider') ?? 'builtin';

  /// Custom OpenAI-compatible endpoint for local LLMs (e.g. http://127.0.0.1:11434/v1 for Ollama).
  String get customLlmEndpoint => _p.getString('customLlmEndpoint') ?? 'http://127.0.0.1:11434/v1';

  /// Custom model name for Ollama / LM Studio (e.g. qwen2.5:7b, qwen2.5:3b, llama3.2).
  String get customLlmModel => _p.getString('customLlmModel') ?? 'qwen2.5:7b';

  /// Optional API key for custom endpoint (usually empty for Ollama).
  String get customLlmApiKey => _p.getString('customLlmApiKey') ?? '';

  /// Hardware recommendation profile: '8gb', '16gb', '32gb'.
  String get hardwareProfile => _p.getString('hardwareProfile') ?? '16gb';
  /// Chosen capture devices; empty means the Windows default.
  String get micDevice => _p.getString('micDevice') ?? '';
  String get speakerDevice => _p.getString('speakerDevice') ?? '';
  double get fontSize => _p.getDouble('fontSize') ?? 20;
  bool get showOriginal => _p.getBool('showOriginal') ?? true;

  /// Last position and size of the floating subtitle window (x, y, width, height).
  Rect? get miniRect {
    final v = _p.getString('miniRect')?.split(',').map(double.tryParse).toList();
    if (v == null || v.length != 4 || v.contains(null)) return null;
    return Rect.fromLTWH(v[0]!, v[1]!, v[2]!, v[3]!);
  }

  /// Last position and size of the OCR overlay window (x, y, width, height).
  Rect? get ocrRect {
    final v = _p.getString('ocrRect')?.split(',').map(double.tryParse).toList();
    if (v == null || v.length != 4 || v.contains(null)) return null;
    return Rect.fromLTWH(v[0]!, v[1]!, v[2]!, v[3]!);
  }

  // Floating subtitle window (shown over Zoom/Teams)
  int get subTextColor => _p.getInt('subTextColor') ?? 0xFFFFFFFF;
  int get subBgColor => _p.getInt('subBgColor') ?? 0xFF111111;
  /// Opacity of the whole subtitle window, 0.3..1.
  double get subOpacity => _p.getDouble('subOpacity') ?? 0.92;
  double get subFont => _p.getDouble('subFont') ?? 26;
  bool get subBold => _p.getBool('subBold') ?? true;
  bool get subShowEnglish => _p.getBool('subShowEnglish') ?? false;
  int get subLines => _p.getInt('subLines') ?? 3;

  Future<void> set(String key, Object value) async {
    if (value is String) await _p.setString(key, value);
    if (value is double) await _p.setDouble(key, value);
    if (value is bool) await _p.setBool(key, value);
    if (value is int) await _p.setInt(key, value);
    notifyListeners();
  }
}

const summaryPrompt = 'Bạn là trợ lý tóm tắt cuộc họp/bài giảng. Đầu vào là bản ghi hội thoại song ngữ Anh/Việt, '
    'mỗi dòng có người nói (Tôi / Đối tác). Bản ghi do máy nhận diện giọng nói tạo ra nên có thể sai từ, '
    'nhất là với giọng Anh-Ấn; hãy suy luận theo ngữ cảnh. Hãy trả lời bằng tiếng Việt, theo cấu trúc:\n'
    '## Các ý chính\n## Quyết định quan trọng\n## Việc cần làm (Action Items)\n'
    'Mỗi action item nêu rõ người phụ trách và thời hạn nếu có. Không bịa thông tin không có trong bản ghi.';

/// Applies glossary lines such as `jira=Jira` to recognised text (whole words, case-insensitive).
String applyGlossary(String text, String glossary) {
  for (final raw in glossary.split('\n')) {
    final i = raw.indexOf('=');
    if (i <= 0) continue;
    final wrong = raw.substring(0, i).trim();
    final right = raw.substring(i + 1).trim();
    if (wrong.isEmpty) continue;
    text = text.replaceAll(RegExp('\\b${RegExp.escape(wrong)}\\b', caseSensitive: false), right);
  }
  return text;
}

class Line {
  Line(this.seconds, this.source, this.original);
  final double seconds;
  final String source;

  /// Recognised text; replaced by the corrected text when Gemini refines the line.
  String original;

  /// Filled in after the text is shown, so the original appears as soon as it is recognised.
  String? translated;

  /// True once Gemini has corrected the English and rewritten the translation.
  bool refined = false;
}

String transcriptText(List<Line> lines) => lines.map((l) {
      final s = sources[l.source]!;
      return '[${stamp(l.seconds)}] ${s.label} (${s.from.toUpperCase()}): ${l.original}\n'
          '[${stamp(l.seconds)}] ${s.label} (${s.to.toUpperCase()}): ${l.translated ?? ''}\n';
    }).join('\n');
