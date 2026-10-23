import 'dart:convert';
import 'package:archive/archive.dart';

/// One saved sentence pair parsed back from a transcript .txt file.
class TranscriptEntry {
  TranscriptEntry(this.seconds, this.speaker, this.original, this.translated, {required this.fromLang});
  final int seconds;
  final String speaker;
  final String original, translated;

  /// Language of [original]: 'EN' or 'VI'.
  final String fromLang;

  /// The Vietnamese side of the pair, whichever direction it was translated.
  String get vietnamese => fromLang == 'VI' ? original : translated;
  String get english => fromLang == 'EN' ? original : translated;
}

final _lineRe = RegExp(r'^\[(\d+):(\d{2})\] (.+?) \((EN|VI)\): ?(.*)$');

/// Parses the text written by `transcriptText` (two lines per sentence: original, then translation).
List<TranscriptEntry> parseTranscript(String text) {
  final entries = <TranscriptEntry>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final a = _lineRe.firstMatch(lines[i].trimRight());
    if (a == null) continue;
    final b = i + 1 < lines.length ? _lineRe.firstMatch(lines[i + 1].trimRight()) : null;
    final sameSentence = b != null && b[1] == a[1] && b[2] == a[2] && b[3] == a[3] && b[4] != a[4];
    entries.add(TranscriptEntry(
      int.parse(a[1]!) * 60 + int.parse(a[2]!),
      a[3]!,
      a[5]!,
      sameSentence ? b[5]! : '',
      fromLang: a[4]!,
    ));
    if (sameSentence) i++;
  }
  return entries;
}

String _two(int n) => n.toString().padLeft(2, '0');

String _clock(int s) => '${_two(s ~/ 60)}:${_two(s % 60)}';

/// Markdown document: optional summary first, then the conversation (Vietnamese in bold, English below).
String toMarkdown(List<TranscriptEntry> entries, {String title = 'Bản ghi cuộc họp', String summary = ''}) {
  final b = StringBuffer('# $title\n\n');
  if (summary.trim().isNotEmpty) {
    b.write('## Tóm tắt\n\n${summary.trim()}\n\n');
  }
  b.write('## Nội dung\n\n');
  for (final e in entries) {
    b.write('**[${_clock(e.seconds)}] ${e.speaker}:** ${e.vietnamese}\n');
    if (e.english.isNotEmpty) b.write('> ${e.english}\n');
    b.write('\n');
  }
  return b.toString();
}

String _srtTime(double sec) {
  final ms = (sec * 1000).round();
  final h = ms ~/ 3600000, m = ms ~/ 60000 % 60, s = ms ~/ 1000 % 60, r = ms % 1000;
  return '${_two(h)}:${_two(m)}:${_two(s)},${r.toString().padLeft(3, '0')}';
}

/// SubRip subtitles with the Vietnamese text. The transcript stores only start times, so each subtitle
/// ends when the next one starts (at most 8 s later, at least 1.5 s).
String toSrt(List<TranscriptEntry> entries) {
  final b = StringBuffer();
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    final start = e.seconds.toDouble();
    final next = i + 1 < entries.length ? entries[i + 1].seconds.toDouble() - 0.1 : start + 8;
    final end = next.clamp(start + 1.5, start + 8);
    b.write('${i + 1}\n${_srtTime(start)} --> ${_srtTime(end)}\n${e.vietnamese}\n\n');
  }
  return b.toString();
}

String _xmlEscape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

/// Microsoft Word (.docx) document: formatted meeting minutes with summary and bilingual dialogue table.
List<int> toDocx(List<TranscriptEntry> entries, {String title = 'Bản ghi cuộc họp', String summary = ''}) {
  final archive = Archive();

  const contentTypes = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>''';

  const rootRels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''';

  const docRels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''';

  const styles = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:docDefaults>
    <w:rPrDefault>
      <w:rPr>
        <w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/>
        <w:sz w:val="22"/>
        <w:szCs w:val="22"/>
        <w:lang w:val="vi-VN"/>
      </w:rPr>
    </w:rPrDefault>
  </w:docDefaults>
</w:styles>''';

  final docBuilder = StringBuffer();
  docBuilder.write('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p>
      <w:pPr>
        <w:spacing w:before="120" w:after="240"/>
        <w:jc w:val="center"/>
      </w:pPr>
      <w:r>
        <w:rPr>
          <w:b/>
          <w:sz w:val="36"/>
          <w:color w:val="1565C0"/>
        </w:rPr>
        <w:t>${_xmlEscape(title)}</w:t>
      </w:r>
    </w:p>
''');

  if (summary.trim().isNotEmpty) {
    docBuilder.write('''
    <w:p>
      <w:pPr>
        <w:spacing w:before="200" w:after="100"/>
      </w:pPr>
      <w:r>
        <w:rPr>
          <w:b/>
          <w:sz w:val="28"/>
          <w:color w:val="0D47A1"/>
        </w:rPr>
        <w:t>Tóm tắt cuộc họp (AI)</w:t>
      </w:r>
    </w:p>
''');

    for (final line in summary.trim().split('\n')) {
      final t = line.trim();
      if (t.isEmpty) continue;
      final isHeader = t.startsWith('#');
      final cleanText = t.replaceAll(RegExp(r'^#+\s*'), '');
      docBuilder.write('''
    <w:p>
      <w:pPr>
        <w:spacing w:before="${isHeader ? '120' : '40'}" w:after="40"/>
      </w:pPr>
      <w:r>
        <w:rPr>
          ${isHeader ? '<w:b/><w:color w:val="1976D2"/><w:sz w:val="24"/>' : '<w:color w:val="263238"/>'}
        </w:rPr>
        <w:t>${_xmlEscape(cleanText)}</w:t>
      </w:r>
    </w:p>
''');
    }
    docBuilder.write('''
    <w:p><w:pPr><w:spacing w:after="200"/></w:pPr></w:p>
''');
  }

  docBuilder.write('''
    <w:p>
      <w:pPr>
        <w:spacing w:before="200" w:after="120"/>
      </w:pPr>
      <w:r>
        <w:rPr>
          <w:b/>
          <w:sz w:val="28"/>
          <w:color w:val="0D47A1"/>
        </w:rPr>
        <w:t>Nội dung chi tiết (Song ngữ)</w:t>
      </w:r>
    </w:p>
''');

  // Table
  docBuilder.write('''
    <w:tbl>
      <w:tblPr>
        <w:tblW w:w="0" w:type="auto"/>
        <w:tblBorders>
          <w:top w:val="single" w:sz="6" w:space="0" w:color="B0BEC5"/>
          <w:left w:val="single" w:sz="6" w:space="0" w:color="B0BEC5"/>
          <w:bottom w:val="single" w:sz="6" w:space="0" w:color="B0BEC5"/>
          <w:right w:val="single" w:sz="6" w:space="0" w:color="B0BEC5"/>
          <w:insideH w:val="single" w:sz="4" w:space="0" w:color="CFD8DC"/>
          <w:insideV w:val="single" w:sz="4" w:space="0" w:color="CFD8DC"/>
        </w:tblBorders>
      </w:tblPr>
      <w:tr>
        <w:trPr><w:tblHeader/></w:trPr>
        <w:tc>
          <w:tcPr><w:tcW w:w="1200" w:type="dxa"/><w:shd w:val="clear" w:color="auto" w:fill="1976D2"/></w:tcPr>
          <w:p><w:pPr><w:jc w:val="center"/><w:spacing w:before="80" w:after="80"/></w:pPr><w:r><w:rPr><w:b/><w:color w:val="FFFFFF"/></w:rPr><w:t>Thời gian</w:t></w:r></w:p>
        </w:tc>
        <w:tc>
          <w:tcPr><w:tcW w:w="1600" w:type="dxa"/><w:shd w:val="clear" w:color="auto" w:fill="1976D2"/></w:tcPr>
          <w:p><w:pPr><w:jc w:val="center"/><w:spacing w:before="80" w:after="80"/></w:pPr><w:r><w:rPr><w:b/><w:color w:val="FFFFFF"/></w:rPr><w:t>Người nói</w:t></w:r></w:p>
        </w:tc>
        <w:tc>
          <w:tcPr><w:tcW w:w="3600" w:type="dxa"/><w:shd w:val="clear" w:color="auto" w:fill="1976D2"/></w:tcPr>
          <w:p><w:pPr><w:jc w:val="center"/><w:spacing w:before="80" w:after="80"/></w:pPr><w:r><w:rPr><w:b/><w:color w:val="FFFFFF"/></w:rPr><w:t>Tiếng Việt</w:t></w:r></w:p>
        </w:tc>
        <w:tc>
          <w:tcPr><w:tcW w:w="3600" w:type="dxa"/><w:shd w:val="clear" w:color="auto" w:fill="1976D2"/></w:tcPr>
          <w:p><w:pPr><w:jc w:val="center"/><w:spacing w:before="80" w:after="80"/></w:pPr><w:r><w:rPr><w:b/><w:color w:val="FFFFFF"/></w:rPr><w:t>Tiếng Anh</w:t></w:r></w:p>
        </w:tc>
      </w:tr>
''');

  for (final e in entries) {
    final isMe = e.speaker == 'Tôi';
    final speakerColor = isMe ? '2E7D32' : '1565C0';
    docBuilder.write('''
      <w:tr>
        <w:tc>
          <w:tcPr><w:tcW w:w="1200" w:type="dxa"/></w:tcPr>
          <w:p><w:pPr><w:jc w:val="center"/><w:spacing w:before="60" w:after="60"/></w:pPr><w:r><w:rPr><w:color w:val="546E7A"/><w:sz w:val="20"/></w:rPr><w:t>${_clock(e.seconds)}</w:t></w:r></w:p>
        </w:tc>
        <w:tc>
          <w:tcPr><w:tcW w:w="1600" w:type="dxa"/></w:tcPr>
          <w:p><w:pPr><w:spacing w:before="60" w:after="60"/></w:pPr><w:r><w:rPr><w:b/><w:color w:val="$speakerColor"/></w:rPr><w:t>${_xmlEscape(e.speaker)}</w:t></w:r></w:p>
        </w:tc>
        <w:tc>
          <w:tcPr><w:tcW w:w="3600" w:type="dxa"/></w:tcPr>
          <w:p><w:pPr><w:spacing w:before="60" w:after="60"/></w:pPr><w:r><w:rPr><w:b/><w:color w:val="212121"/></w:rPr><w:t>${_xmlEscape(e.vietnamese)}</w:t></w:r></w:p>
        </w:tc>
        <w:tc>
          <w:tcPr><w:tcW w:w="3600" w:type="dxa"/></w:tcPr>
          <w:p><w:pPr><w:spacing w:before="60" w:after="60"/></w:pPr><w:r><w:rPr><w:i/><w:color w:val="616161"/></w:rPr><w:t>${_xmlEscape(e.english)}</w:t></w:r></w:p>
        </w:tc>
      </w:tr>
''');
  }

  docBuilder.write('''
    </w:tbl>
    <w:sectPr>
      <w:pgSz w:w="11906" w:h="16838"/>
      <w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/>
    </w:sectPr>
  </w:body>
</w:document>''');

  void add(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add('[Content_Types].xml', contentTypes);
  add('_rels/.rels', rootRels);
  add('word/_rels/document.xml.rels', docRels);
  add('word/styles.xml', styles);
  add('word/document.xml', docBuilder.toString());

  final zipEncoder = ZipEncoder();
  return zipEncoder.encode(archive)!;
}
