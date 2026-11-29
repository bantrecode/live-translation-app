import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/data/export.dart';

const sample = '''[00:05] Đối tác (EN): Hello everyone.
[00:05] Đối tác (VI): Xin chào mọi người.

[01:02] Tôi (VI): Cảm ơn, tôi nghe rõ.
[01:02] Tôi (EN): Thanks, I can hear you.
''';

void main() {
  test('parses pairs in both directions', () {
    final e = parseTranscript(sample);
    expect(e.length, 2);
    expect(e[0].seconds, 5);
    expect(e[0].vietnamese, 'Xin chào mọi người.');
    expect(e[0].english, 'Hello everyone.');
    expect(e[1].seconds, 62);
    expect(e[1].speaker, 'Tôi');
    expect(e[1].vietnamese, 'Cảm ơn, tôi nghe rõ.');
    expect(e[1].english, 'Thanks, I can hear you.');
  });

  test('a sentence with a missing translation is kept', () {
    final e = parseTranscript('[00:01] Đối tác (EN): Only the original\n');
    expect(e.single.original, 'Only the original');
    expect(e.single.translated, '');
  });

  test('markdown has summary, Vietnamese text and quoted English', () {
    final md = toMarkdown(parseTranscript(sample), summary: 'Ý chính');
    expect(md, contains('## Tóm tắt'));
    expect(md, contains('**[00:05] Đối tác:** Xin chào mọi người.'));
    expect(md, contains('> Hello everyone.'));
  });

  test('srt has numbered cues with comma milliseconds and Vietnamese text', () {
    final srt = toSrt(parseTranscript(sample));
    expect(srt, startsWith('1\n00:00:05,000 --> 00:00:13,000\nXin chào mọi người.'));
    expect(srt, contains('2\n00:01:02,000 --> 00:01:10,000\nCảm ơn, tôi nghe rõ.'));
  });

  test('docx generates valid zip bytes with required xml parts', () {
    final bytes = toDocx(parseTranscript(sample), title: 'Cuộc họp test', summary: 'Nội dung tóm tắt');
    expect(bytes, isNotEmpty);
    final archive = ZipDecoder().decodeBytes(bytes);
    expect(archive.findFile('word/document.xml'), isNotNull);
    expect(archive.findFile('[Content_Types].xml'), isNotNull);
    expect(archive.findFile('_rels/.rels'), isNotNull);
    final docXml = utf8.decode(archive.findFile('word/document.xml')!.content as List<int>);
    expect(docXml, contains('Cuộc họp test'));
    expect(docXml, contains('Nội dung tóm tắt'));
    expect(docXml, contains('Xin chào mọi người.'));
    expect(docXml, contains('Hello everyone.'));
  });
}
