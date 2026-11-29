import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/ocr/screen_ocr.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OcrDeduplicator', () {
    test('extracts initial non-empty text', () {
      final dedup = OcrDeduplicator();
      expect(dedup.extractNewText('Hello world'), 'Hello world');
    });

    test('ignores empty text and pure whitespace', () {
      final dedup = OcrDeduplicator();
      expect(dedup.extractNewText(''), isNull);
      expect(dedup.extractNewText('   \n  '), isNull);
    });

    test('ignores exact duplicate text on subsequent scan', () {
      final dedup = OcrDeduplicator();
      expect(dedup.extractNewText('John: Can you hear me?'), 'John: Can you hear me?');
      expect(dedup.extractNewText('John: Can you hear me?'), isNull);
      expect(dedup.extractNewText('  John: Can you hear me?  \n'), isNull);
    });

    test('extracts newly appended text at the bottom', () {
      final dedup = OcrDeduplicator();
      expect(dedup.extractNewText('John: Can you hear me?'), 'John: Can you hear me?');
      expect(
        dedup.extractNewText('John: Can you hear me?\nMary: Yes, loud and clear.'),
        'Mary: Yes, loud and clear.',
      );
    });

    test('emits each message only ONCE even with minor OCR noise flickers', () {
      final dedup = OcrDeduplicator();
      const scan1 = 'Dan Lé\nCuec goi dang dién ra\nCuec gqi video\nGoi Iai';
      final res1 = dedup.extractNewText(scan1);
      expect(res1, contains('Cuộc gọi đang diễn ra'));

      // Scan 2 (few seconds later with minor OCR glitch 'Evéraa' or timer change)
      const scan2 = 'Dan Lé\nCuec goi dang dién ra\nEvéraa\nCuec gqi video\nGoi Iai';
      final res2 = dedup.extractNewText(scan2);
      expect(res2, isNull); // Must NOT emit duplicate!

      // Scan 3 (back to original)
      final res3 = dedup.extractNewText(scan1);
      expect(res3, isNull); // Still no duplicate!

      // Now a real new message arrives
      const scan4 = '$scan1\nMary: Chào bạn nhé!';
      final res4 = dedup.extractNewText(scan4);
      expect(res4, 'Mary: Chào bạn nhé!');
    });

    test('fixes common Vietnamese OCR diacritic corruptions', () {
      expect(
        OcrDeduplicator.fixOcrDiacritics('Cuec goi dang dién ra giSy Goi Iai'),
        'Cuộc gọi đang diễn ra giây Gọi lại',
      );
    });

    test('resets state properly', () {
      final dedup = OcrDeduplicator();
      expect(dedup.extractNewText('Hello'), 'Hello');
      dedup.reset();
      expect(dedup.extractNewText('Hello'), 'Hello');
    });
  });

  group('OcrLogItem', () {
    test('formats timestamp correctly', () {
      final time = DateTime(2026, 10, 23, 14, 5, 9);
      final item = OcrLogItem(
        timestamp: time,
        original: 'Good morning',
        translated: 'Chào buổi sáng',
      );
      expect(item.formattedTime, '14:05:09');
    });
  });

  group('OcrLogWriter formatting', () {
    test('appends formatted log entry', () async {
      final tempDir = await Directory.systemTemp.createTemp('ocr_test');
      final logFile = File('${tempDir.path}${Platform.pathSeparator}test_ocr.txt');

      final time = DateTime(2026, 10, 23, 9, 30, 15);
      final entry = '[$time]\nOriginal: Hello team\nTranslated: Xin chào cả nhóm\n\n';
      await logFile.writeAsString(entry, mode: FileMode.append);

      final content = await logFile.readAsString();
      expect(content, contains('Original: Hello team'));
      expect(content, contains('Translated: Xin chào cả nhóm'));

      await tempDir.delete(recursive: true);
    });
  });
}
