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
