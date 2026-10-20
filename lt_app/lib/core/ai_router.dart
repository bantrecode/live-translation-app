import 'dart:convert';

import 'package:http/http.dart' as http;

import 'gemini.dart';
import 'local_ai.dart';
import 'services.dart';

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
      'max_tokens': 2000,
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

const _partPrompt = 'Đây là MỘT PHẦN của bản ghi cuộc họp/bài giảng song ngữ Anh/Việt (có thể sai từ do nhận diện giọng nói). '
    'Hãy ghi lại bằng tiếng Việt, dạng gạch đầu dòng ngắn gọn: các ý chính, quyết định, và việc cần làm (nếu có). '
    'Không bịa thông tin.';

/// Summary with the small local model. Long transcripts are summarised piece by piece, then merged,
/// because the local model has a small context window.
Future<String> summarizeLocal(LocalLlm llm, String transcript) async {
  final chunks = chunkTranscript(transcript, 6000);
  if (chunks.length == 1) return llm.generate(chunks.first, system: summaryPrompt);
  final partials = <String>[];
  for (final c in chunks) {
    partials.add(await llm.generate(c, system: _partPrompt, maxTokens: 700));
  }
  return llm.generate(
    'Các tóm tắt từng phần của cùng một cuộc họp, theo thứ tự thời gian:\n\n${partials.join('\n\n---\n\n')}',
    system: summaryPrompt,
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

const _refineLocalPrompt = 'Below are lines of an automatic transcript of a live English talk (the speaker may have a strong accent, '
    'so there are recognition errors) with a rough Vietnamese translation. For every line, fix obvious English recognition errors '
    'using the neighbouring lines, then give a clear natural Vietnamese translation of the corrected English. '
    'Reply with JSON only: {"lines":[{"id":0,"english":"...","vietnamese":"..."}]} keeping every id.';

/// Corrects recognised English lines and rewrites their translation with the local model. Slow on CPU,
/// so it works in small batches and is only used after recording has stopped.
Future<Map<int, RefineResult>> refineLocal(LocalLlm llm, List<RefineItem> items) async {
  final text = await llm.generate(
    '$_refineLocalPrompt\n\n${jsonEncode([
          for (final i in items) {'id': i.id, 'english': i.original, 'rough_vietnamese': i.draft}
        ])}',
    json: true,
    maxTokens: 1200,
  );
  final out = <int, RefineResult>{};
  final decoded = jsonDecode(text);
  final list = decoded is Map ? (decoded['lines'] as List? ?? const []) : decoded as List;
  for (final r in list) {
    final id = r['id'];
    final english = (r['english'] as String? ?? '').trim();
    final vi = (r['vietnamese'] as String? ?? '').trim();
    if (id is int && english.isNotEmpty && vi.isNotEmpty) out[id] = RefineResult(english, vi);
  }
  return out;
}
