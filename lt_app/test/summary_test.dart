import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/ai/ai_router.dart';
import 'package:live_translation/core/data/services.dart';

void main() {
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

