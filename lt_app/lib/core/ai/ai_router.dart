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

Future<String> _claude(String key, String transcript) async {
  final res = await http.post(
    Uri.parse('https://api.anthropic.com/v1/messages'),
    headers: {'x-api-key': key, 'anthropic-version': '2023-06-01', 'content-type': 'application/json'},
    body: jsonEncode({
      'model': 'claude-sonnet-5-5',
      'max_tokens': 4096,
      'system': summaryPrompt,
      'messages': [
        {'role': 'user', 'content': transcript}
      ],
    }),
  );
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

/// Summary with "online first" priority: Gemini, then Claude, then the local model.
/// Offline mode, or a device without internet ([online] false), goes straight to the local model.
Future<AiResult<String>> summarizeRouted(Settings s, LocalAi ai, String transcript, {bool online = true}) async {
  if (transcript.trim().isEmpty) throw Exception('Chưa có nội dung để tóm tắt');
  final errors = <String>[];
  if (!s.offlineMode && online) {
    if (s.geminiKey.isNotEmpty) {
      try {
        return AiResult(await geminiGenerate(s.geminiKey, s.geminiModel, transcript, system: summaryPrompt), 'Gemini');
      } catch (e) {
        errors.add('Gemini: $e');
      }
    }
    if (s.anthropicKey.isNotEmpty) {
      try {
        return AiResult(await _claude(s.anthropicKey, transcript), 'Claude');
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
