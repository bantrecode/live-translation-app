import '../data/services.dart';
import 'ai_router.dart';
import 'gemini.dart';
import 'local_ai.dart';

/// Study material that can be made from one recording, each saved next to it as `<record>.<ext>.md`.
enum StudyKind {
  vocab('vocab', 'Từ vựng chuyên ngành', 'Thuật ngữ tiếng Anh kèm nghĩa, giải thích và ví dụ lấy từ chính bài giảng', 16000),
  lesson('lesson', 'Bài học chi tiết', 'Viết lại bài giảng thành giáo trình dễ hiểu: khái niệm, giải thích, ví dụ, lỗi hay gặp', 32000),
  cards('cards', 'Thẻ ôn tập (hỏi - đáp)', 'Các thẻ hỏi đáp ngắn để tự kiểm tra; xuất được sang Anki', 16000),
  quiz('quiz', 'Trắc nghiệm tự kiểm tra', '10 câu trắc nghiệm có đáp án và lời giải thích', 12000),
  cheat('cheat', 'Tóm tắt 1 trang (ôn nhanh)', 'Những điều cốt lõi nhất để đọc lại trước buổi họp hoặc kỳ thi', 8000);

  const StudyKind(this.ext, this.title, this.hint, this.maxTokens);
  final String ext;
  final String title;
  final String hint;
  final int maxTokens;

  String get fileSuffix => '.$ext.md';

  String get prompt => '$_base\n\n$_task';

  static const _base = '''
Bạn là gia sư giúp một người Việt tự học từ bản ghi một bài giảng/cuộc họp song ngữ Anh - Việt (mỗi câu có bản gốc và bản dịch).
Người học muốn hiểu sâu và nhớ lâu. Chỉ dùng thông tin có trong bản ghi; nếu cần giải thích thêm kiến thức nền thì ghi rõ "(bổ sung)".
Bản ghi do máy nhận diện giọng nói nên có thể sai tên riêng hoặc thuật ngữ; hãy sửa cho đúng khi bạn chắc chắn.
Viết bằng tiếng Việt, giữ nguyên thuật ngữ tiếng Anh. Dùng Markdown (tiêu đề ##, danh sách -, chữ đậm **).''';

  String get _task => switch (this) {
        StudyKind.vocab => '''
NHIỆM VỤ: lập BẢNG TỪ VỰNG CHUYÊN NGÀNH từ bản ghi.
- Chọn các thuật ngữ, tên giao thức/thiết bị/tính năng, cụm động từ chuyên môn mà người học cần biết. Bỏ từ thông dụng.
- Gom theo nhóm chủ đề (## tên nhóm). Mỗi mục đúng định dạng một dòng:
- **Thuật ngữ** /phiên âm nếu khó đọc/ (loại từ) — nghĩa tiếng Việt. Giải thích: 1-2 câu dễ hiểu. Ví dụ: "câu tiếng Anh lấy từ bài" → bản dịch.
- Cuối cùng thêm mục "## Cụm hay dùng" gồm 5-10 cụm/câu mẫu người giảng hay nói.
- Không bỏ sót thuật ngữ nào có xuất hiện từ hai lần trở lên.''',
        StudyKind.lesson => '''
NHIỆM VỤ: viết lại bản ghi thành BÀI HỌC CHI TIẾT như một giáo trình, để người chưa dự buổi này vẫn học được.
Cấu trúc:
## Mục tiêu bài học (3-5 ý)
## Kiến thức cần có trước
## Nội dung (chia thành các mục nhỏ theo trình tự bài giảng; mỗi mục: khái niệm → giải thích dễ hiểu → ví dụ hoặc các bước thao tác → lưu ý/lỗi hay gặp)
## Thuật ngữ quan trọng (liệt kê ngắn, kèm nghĩa)
## Những điều cần nhớ
## Câu hỏi tự suy ngẫm (3-5 câu)
Giữ đầy đủ số liệu, tên, thông số, từng bước thao tác. Không rút gọn thành vài dòng.''',
        StudyKind.cards => '''
NHIỆM VỤ: tạo THẺ ÔN TẬP hỏi - đáp (flashcard), mỗi thẻ kiểm tra MỘT ý nhỏ, 20-40 thẻ tuỳ độ dài bài.
ĐỊNH DẠNG BẮT BUỘC, mỗi thẻ đúng hai dòng rồi một dòng trống, không đánh số, không thêm chữ nào khác:
H: câu hỏi ngắn (có thể hỏi nghĩa của thuật ngữ, khái niệm, lý do, bước thực hiện, so sánh)
Đ: câu trả lời ngắn gọn, đủ ý (kèm thuật ngữ tiếng Anh)''',
        StudyKind.quiz => '''
NHIỆM VỤ: ra 10 câu TRẮC NGHIỆM kiểm tra mức hiểu bài (không chỉ nhớ máy móc), từ dễ đến khó.
Mỗi câu:
**Câu N.** nội dung câu hỏi
- A. ...
- B. ...
- C. ...
- D. ...
**Đáp án:** chữ cái đúng. **Giải thích:** 1-2 câu vì sao đúng và vì sao các phương án còn lại sai.
Các phương án sai phải hợp lý, không lộ liễu. Đáp án đúng phân bố đều giữa A, B, C, D.''',
        StudyKind.cheat => '''
NHIỆM VỤ: lập TÓM TẮT MỘT TRANG để ôn nhanh, tối đa khoảng 350 từ:
## Ý chính (3-5 gạch đầu dòng)
## Thuật ngữ phải nhớ (tối đa 10, mỗi thuật ngữ một dòng kèm nghĩa)
## Quy trình / công thức / thông số quan trọng
## 3 điều dễ nhầm''',
      };
}

/// Runs one generation per transcript piece when the recording is long, then merges the pieces.
/// [merge] tells the model how to combine pieces; null means just join them (used by the small local model).
Future<String> studyWith(SummaryGen gen, String transcript, StudyKind kind, {int single = 28000, int part = 16000, bool merge = true}) async {
  if (transcript.length <= single) return gen(transcript, kind.prompt, kind.maxTokens);
  final chunks = chunkTranscript(transcript, part);
  final parts = <String>[];
  for (var i = 0; i < chunks.length; i++) {
    parts.add(await gen('PHẦN ${i + 1}/${chunks.length} CỦA BẢN GHI (chỉ làm cho phần này):\n\n${chunks[i]}', kind.prompt, kind.maxTokens));
  }
  if (!merge) return parts.join('\n\n');
  final instruction = switch (kind) {
    StudyKind.cards => 'Gộp các thẻ sau thành một bộ duy nhất, bỏ thẻ trùng ý, giữ đúng định dạng H:/Đ:.',
    StudyKind.quiz => 'Chọn và sắp xếp lại thành đúng 10 câu hay nhất, không trùng ý, đánh số lại, giữ đúng định dạng.',
    StudyKind.cheat => 'Hợp nhất thành MỘT trang ôn nhanh duy nhất theo đúng cấu trúc, tối đa khoảng 350 từ.',
    StudyKind.vocab => 'Gộp các bảng từ vựng sau thành một bảng duy nhất, bỏ mục trùng (giữ ví dụ tốt nhất), giữ nhóm chủ đề và định dạng.',
    StudyKind.lesson => 'Ghép các phần sau thành một bài học liền mạch theo đúng cấu trúc, giữ đầy đủ chi tiết, không lặp mục.',
  };
  return gen('$instruction\n\n${[for (var i = 0; i < parts.length; i++) '=== PHẦN ${i + 1} ===\n${parts[i]}'].join('\n\n')}', kind.prompt, kind.maxTokens);
}

/// Online first (Gemini, then Claude), then the local model; same order as the summary.
Future<AiResult<String>> generateStudy(Settings s, LocalAi ai, String transcript, StudyKind kind, {bool online = true}) async {
  if (transcript.trim().isEmpty) throw Exception('Chưa có nội dung để tạo tài liệu học');
  final errors = <String>[];
  if (!s.offlineMode && online) {
    if (s.geminiKey.isNotEmpty) {
      try {
        final t = await studyWith(
            (t, sys, max) => geminiGenerate(s.geminiKey, s.geminiModel, t, system: sys, maxTokens: max, timeout: const Duration(minutes: 5)),
            transcript,
            kind);
        return AiResult(t, 'Gemini');
      } catch (e) {
        errors.add('Gemini: $e');
      }
    }
    if (s.anthropicKey.isNotEmpty) {
      try {
        final t = await studyWith((t, sys, max) => claudeText(s.anthropicKey, t, system: sys, maxTokens: max > 16000 ? 16000 : max), transcript, kind);
        return AiResult(t, 'Claude');
      } catch (e) {
        errors.add('Claude: $e');
      }
    }
  }
  if (ai.llm.available) {
    try {
      final t = await studyWith((t, sys, max) => ai.llm.generate(t, system: sys, maxTokens: max > 2500 ? 2500 : max), transcript, kind,
          single: 6000, part: 6000, merge: false);
      return AiResult(t, 'AI trên máy (${ai.llm.modelName})');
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

class Flashcard {
  Flashcard(this.question, this.answer);
  final String question;
  final String answer;
}

/// Reads `H:` / `Đ:` pairs (also `Q:`/`A:`), tolerating bold markers and extra blank lines.
List<Flashcard> parseFlashcards(String text) {
  final cards = <Flashcard>[];
  String? q;
  final qRe = RegExp(r'^\W*(?:H|Q)\s*:\s*\**\s*(.+)$', caseSensitive: false);
  final aRe = RegExp(r'^\W*(?:Đ|D|A)\s*:\s*\**\s*(.+)$', caseSensitive: false);
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    final qm = qRe.firstMatch(line);
    if (qm != null) {
      q = qm.group(1)!.trim();
      continue;
    }
    final am = aRe.firstMatch(line);
    if (am != null && q != null) {
      cards.add(Flashcard(q, am.group(1)!.trim()));
      q = null;
    }
  }
  return cards;
}

/// Tab-separated text Anki imports directly (File > Import): front, back.
String toAnkiTsv(List<Flashcard> cards) {
  String clean(String s) => s.replaceAll(RegExp(r'[\t\r\n]+'), ' ').trim();
  return cards.map((c) => '${clean(c.question)}\t${clean(c.answer)}').join('\n');
}
