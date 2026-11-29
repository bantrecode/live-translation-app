import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/ai/ai_router.dart';
import 'package:live_translation/core/data/services.dart';

void main() {
  detailedSummaryTests();
  group('Comprehensive AI Summary Principles', () {
    test('summaryPrompt preserves core information principles', () {
      expect(summaryPrompt, contains('BẢO TOÀN THÔNG TIN QUAN TRỌNG HƠN VIỆC GIẢM ĐỘ DÀI'));
      expect(summaryPrompt, contains('TỰ ĐỘNG THÍCH ỨNG CẤU TRÚC THEO THỂ LOẠI NỘI DUNG'));
      expect(summaryPrompt, contains('CUỘC HỌP / ĐIỀU HÀNH DỰ ÁN'));
      expect(summaryPrompt, contains('HỌC TẬP / BÀI GIẢNG / ĐÀO TẠO'));
      expect(summaryPrompt, contains('THẢO LUẬN KỸ THUẬT / CÔNG NGHỆ / THIẾT KẾ'));
      expect(summaryPrompt, contains('Kế hoạch hành động (Action Items)'));
      expect(summaryPrompt, contains('Thời hạn (Deadline)'));
      expect(summaryPrompt, contains('KIỂM TRA CHẤT LƯỢNG'));
      expect(summaryPrompt, contains('Đã xác nhận / Quyết định chính thức'));
      expect(summaryPrompt, contains('Đang thảo luận / Đề xuất'));
    });

    test('chunkTranscript preserves entire transcript without missing lines', () {
      final sample = List.generate(100, (i) => '[00:${i.toString().padLeft(2, '0')}] Người $i: Nội dung trao đổi quan trọng số $i với số liệu $i% và deadline ngày $i.').join('\n');
      final chunks = chunkTranscript(sample, 800);
      expect(chunks.length, greaterThan(1));

      // Ensure every single line in sample is contained in one of the chunks
      for (final line in sample.split('\n')) {
        final found = chunks.any((c) => c.contains(line));
        expect(found, isTrue, reason: 'Line "$line" was lost during chunking');
      }
    });

    test('chunkTranscript single small transcript does not chunk', () {
      const short = '[00:05] Tôi (VI): Xin chào đối tác.\n[00:10] Đối tác (EN): Hello team.';
      final chunks = chunkTranscript(short, 6000);
      expect(chunks.length, equals(1));
      expect(chunks.first.trim(), equals(short.trim()));
    });
  });
}


void detailedSummaryTests() {
  group('Detailed summary', () {
    test('short transcript: one call with the detailed prompt and a large output budget', () async {
      final calls = <(String, int)>[];
      final out = await summarizeWith((t, sys, max) async {
        calls.add((sys, max));
        return 'BIEN BAN';
      }, '[00:01] A: hi', full: true);
      expect(out, 'BIEN BAN');
      expect(calls.length, 1);
      expect(calls.single.$1, summaryPromptDetailed);
      expect(calls.single.$2, greaterThanOrEqualTo(16000));
    });

    test('long transcript: notes per part, then one merge that contains every note', () async {
      final line = 'x' * 200;
      final transcript = List.generate(400, (i) => '[00:${i % 60}] N$i: $line').join('\n'); // ~84k chars
      final prompts = <String>[];
      final systems = <String>[];
      var n = 0;
      final out = await summarizeWith((t, sys, max) async {
        prompts.add(t);
        systems.add(sys);
        return 'NOTE${n++}';
      }, transcript, full: true);
      final parts = prompts.length - 1;
      expect(parts, greaterThan(2));
      expect(systems.take(parts).every((s) => s == partPromptDetailed), isTrue);
      expect(systems.last, summaryPromptDetailed);
      for (var i = 0; i < parts; i++) {
        expect(prompts.last, contains('NOTE$i'));
      }
      // every original line went to exactly one part
      for (final l in ['N0:', 'N199:', 'N399:']) {
        expect(prompts.take(parts).where((p) => p.contains(l)).length, 1);
      }
      expect(out, 'NOTE$parts');
    });

    test('short style keeps the old prompt', () async {
      String? used;
      await summarizeWith((t, sys, max) async => used = sys, 'abc', full: false);
      expect(used, summaryPrompt);
    });

    test('detailed prompt demands completeness', () {
      expect(summaryPromptDetailed, contains('KHÔNG GIỚI HẠN ĐỘ DÀI'));
      expect(summaryPromptDetailed, contains('TỪ ĐẦU ĐẾN CUỐI'));
      expect(summaryPromptDetailed, contains('Kế hoạch hành động (Action Items)'));
    });
  });
}
