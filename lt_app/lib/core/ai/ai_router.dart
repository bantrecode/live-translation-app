import 'dart:convert';

import 'package:http/http.dart' as http;

import 'gemini.dart';
import 'local_ai.dart';
import '../data/services.dart';

/// Result of a text-generation task together with the engine that produced it (shown to the user).
class AiResult<T> {
  AiResult(this.value, this.by);
  final T value;
  final String by;
}

Future<String> _claude(String key, String transcript, {String system = summaryPrompt, int maxTokens = 4096}) async {
  final res = await http.post(
    Uri.parse('https://api.anthropic.com/v1/messages'),
    headers: {'x-api-key': key, 'anthropic-version': '2023-06-01', 'content-type': 'application/json'},
    body: jsonEncode({
      'model': 'claude-sonnet-5-5',
      'max_tokens': maxTokens,
      'system': system,
      'messages': [
        {'role': 'user', 'content': transcript}
      ],
    }),
  ).timeout(const Duration(minutes: 6));
  if (res.statusCode != 200) throw Exception('Claude ${res.statusCode}: ${res.body}');
  final content = jsonDecode(utf8.decode(res.bodyBytes))['content'] as List;
  return content.where((b) => b['type'] == 'text').map((b) => b['text']).join();
}

/// Splits a transcript on line boundaries into pieces of at most [maxChars] characters.
List<String> chunkTranscript(String text, int maxChars) {
  final chunks = <String>[];
  final cur = StringBuffer();
  for (final line in text.split('\n')) {
    if (cur.length + line.length + 1 > maxChars && cur.isNotEmpty) {
      chunks.add(cur.toString());
      cur.clear();
    }
    cur.writeln(line);
  }
  if (cur.isNotEmpty) chunks.add(cur.toString());
  return chunks;
}

const _partPrompt = '''
Bạn là chuyên gia phân tích dữ liệu. Đây là MỘT PHẦN theo trình tự thời gian của bản ghi cuộc họp/bài giảng song ngữ Anh/Việt.
Nhiệm vụ của bạn là trích xuất và BẢO TOÀN TRỌN VẸN TẤT CẢ các thông tin có giá trị trong đoạn này bằng tiếng Việt, KHÔNG cắt xén làm mất dữ liệu:
- Ghi lại toàn bộ: sự kiện, số liệu, con số đo lường, mốc thời gian, deadline, tên người, tên công cụ, thuật ngữ chuyên ngành.
- Ghi lại các khái niệm, giải thích, luận điểm, ví dụ, quy trình, đề xuất, ý kiến phản biện.
- Giữ lại các điều kiện đi kèm ("nếu...", "chỉ khi..."), ngoại lệ, giới hạn kỹ thuật, cảnh báo và điểm chưa thống nhất.
- Phân biệt rõ: việc đã chốt/quyết định vs ý kiến đang thảo luận vs câu hỏi tồn đọng.
- Trình bày dạng các mục rõ ràng, mạch lạc để chuẩn bị cho bước tổng hợp cuối cùng.
''';

/// Summary with the small local model. Long transcripts are summarised piece by piece, then merged,
/// preserving all extracted facts without losing data across chunks.
Future<String> summarizeLocal(LocalLlm llm, String transcript) async {
  final chunks = chunkTranscript(transcript, 6000);
  if (chunks.length == 1) return llm.generate(chunks.first, system: summaryPrompt, maxTokens: 2500);
  final partials = <String>[];
  for (var i = 0; i < chunks.length; i++) {
    partials.add(await llm.generate(
      'PHẦN ${i + 1}/${chunks.length} CỦA BẢN GHI:\n\n${chunks[i]}',
      system: _partPrompt,
      maxTokens: 1200,
    ));
  }
  return llm.generate(
    'Dưới đây là các phần phân tích chi tiết trích xuất theo trình tự thời gian từ bản ghi gốc:\n\n'
    '${partials.join('\n\n--- HẾT PHẦN ---\n\n')}\n\n'
    'Hãy tổng hợp toàn bộ các phần trên thành một BẢN TỔNG HỢP TOÀN DIỆN, BẢO TOÀN TRỌN VẸN MỌI THÔNG TIN VÀ DỮ KIỆN QUAN TRỌNG theo đúng hướng dẫn hệ thống.',
    system: summaryPrompt,
    maxTokens: 3000,
  );
}

/// One text generation call of an online model: (text, system prompt, max output tokens) -> answer.
typedef SummaryGen = Future<String> Function(String text, String system, int maxTokens);

/// Transcripts longer than this are not sent in one piece: each ~[_partChars] block is turned into detailed
/// notes first, then the notes are merged. This keeps long recordings complete (one call would otherwise
/// squeeze hours of talk into a few paragraphs).
const _singleCallChars = 28000;
const _partChars = 16000;

Future<String> summarizeWith(SummaryGen gen, String transcript, {required bool full}) async {
  if (!full) return gen(transcript, summaryPrompt, 8192);
  if (transcript.length <= _singleCallChars) return gen(transcript, summaryPromptDetailed, 32000);
  final chunks = chunkTranscript(transcript, _partChars);
  final notes = <String>[];
  for (var i = 0; i < chunks.length; i++) {
    notes.add(await gen('PHẦN ${i + 1}/${chunks.length} CỦA BẢN GHI:\n\n${chunks[i]}', partPromptDetailed, 16000));
  }
  return gen(
    'Dưới đây là GHI CHÚ CHI TIẾT của ${chunks.length} phần liên tiếp của một bản ghi dài (theo thứ tự thời gian). '
    'Hãy lập BIÊN BẢN CHI TIẾT hoàn chỉnh cho toàn bộ bản ghi theo đúng hướng dẫn hệ thống; giữ lại MỌI ý, số liệu, '
    'tên và bước thao tác trong các ghi chú, không rút gọn.\n\n'
    '${[for (var i = 0; i < notes.length; i++) '=== PHẦN ${i + 1} ===\n${notes[i]}'].join('\n\n')}',
    summaryPromptDetailed,
    32000,
  );
}

/// Summary with "online first" priority: Gemini, then Claude, then the local model.
/// Offline mode, or a device without internet ([online] false), goes straight to the local model.
/// [full] asks for an exhaustive minutes document instead of a short summary.
Future<AiResult<String>> summarizeRouted(Settings s, LocalAi ai, String transcript,
    {bool online = true, bool full = true}) async {
  if (transcript.trim().isEmpty) throw Exception('Chưa có nội dung để tóm tắt');
  final errors = <String>[];
  if (!s.offlineMode && online) {
    if (s.geminiKey.isNotEmpty) {
      try {
        final text = await summarizeWith(
            (t, sys, max) => geminiGenerate(s.geminiKey, s.geminiModel, t,
                system: sys, maxTokens: max, timeout: const Duration(minutes: 5)),
            transcript,
            full: full);
        return AiResult(text, 'Gemini');
      } catch (e) {
        errors.add('Gemini: $e');
      }
    }
    if (s.anthropicKey.isNotEmpty) {
      try {
        final text = await summarizeWith(
            (t, sys, max) => _claude(s.anthropicKey, t, system: sys, maxTokens: max > 16000 ? 16000 : max), transcript,
            full: full);
        return AiResult(text, 'Claude');
      } catch (e) {
        errors.add('Claude: $e');
      }
    }
  }
  if (ai.llm.available) {
    try {
      return AiResult(await summarizeLocal(ai.llm, transcript), 'AI trên máy (${ai.llm.modelName})');
    } catch (e) {
      errors.add('AI trên máy: $e');
    }
  } else {
    errors.add('Chưa có AI chạy trên máy');
  }
  if (!s.offlineMode && s.geminiKey.isEmpty && s.anthropicKey.isEmpty && !ai.llm.available) {
    throw Exception('Cần Gemini API key (miễn phí) hoặc AI chạy trên máy. Xem tab Cài đặt.');
  }
  throw Exception(errors.join('\n'));
}

const _refineLocalPrompt = 'Below are lines of an automatic bilingual meeting transcript (English and Vietnamese) with recognition errors and rough draft translations. '
    'For lines spoken by partner_english: fix English recognition errors and provide natural Vietnamese translation. '
    'For lines spoken by me_vietnamese: fix Vietnamese recognition errors and provide natural English translation. '
    'Reply with JSON only: {"lines":[{"id":0,"original":"...","translation":"..."}]} keeping every id.';

/// Corrects recognised lines and rewrites their translation with the local model.
Future<Map<int, RefineResult>> refineLocal(LocalLlm llm, List<RefineItem> items) async {
  final text = await llm.generate(
    '$_refineLocalPrompt\n\n${jsonEncode([
          for (final i in items) {
            'id': i.id,
            'speaker': i.source == 'mic' ? 'me_vietnamese' : 'partner_english',
            'original': i.original,
            'rough_translation': i.draft,
          }
        ])}',
    json: true,
    maxTokens: 1200,
  );
  final out = <int, RefineResult>{};
  final decoded = jsonDecode(text);
  final list = decoded is Map ? (decoded['lines'] as List? ?? const []) : decoded as List;
  for (final r in list) {
    final id = r['id'];
    final orig = (r['original'] as String? ?? r['english'] as String? ?? '').trim();
    final trans = (r['translation'] as String? ?? r['vietnamese'] as String? ?? '').trim();
    if (id is int && orig.isNotEmpty && trans.isNotEmpty) out[id] = RefineResult(orig, trans);
  }
  return out;
}

/// Public entry to the Claude text call, for other AI features (study material).
Future<String> claudeText(String key, String text, {required String system, int maxTokens = 4096}) =>
    _claude(key, text, system: system, maxTokens: maxTokens);
