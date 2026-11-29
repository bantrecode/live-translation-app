import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// Small Markdown renderer for AI summaries: headings, **bold**, `code`, bullet and numbered lists,
/// horizontal rules and pipe tables. Text is selectable. (No external package needed.)
class MarkdownView extends StatelessWidget {
  const MarkdownView(this.data, {super.key, this.fontSize = 15});
  final String data;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final blocks = <Widget>[];
    final lines = data.split('\n');
    var i = 0;
    while (i < lines.length) {
      final raw = lines[i];
      final line = raw.trimRight();
      final t = line.trim();
      if (t.isEmpty) {
        i++;
        continue;
      }
      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(t)) {
        blocks.add(const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Divider(height: 1)));
        i++;
        continue;
      }
      final h = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(t);
      if (h != null) {
        final level = h[1]!.length;
        final size = fontSize * (level == 1 ? 1.45 : level == 2 ? 1.25 : level == 3 ? 1.12 : 1.04);
        blocks.add(Padding(
          padding: EdgeInsets.only(top: level <= 2 ? 16 : 10, bottom: 4),
          child: _rich(context, h[2]!, TextStyle(fontSize: size, fontWeight: FontWeight.w800, height: 1.3)),
        ));
        i++;
        continue;
      }
      if (t.startsWith('|') && i + 1 < lines.length && RegExp(r'^\|?[\s:|-]+\|[\s:|-]*$').hasMatch(lines[i + 1].trim())) {
        final rows = <List<String>>[];
        rows.add(_cells(t));
        i += 2;
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          rows.add(_cells(lines[i].trim()));
          i++;
        }
        blocks.add(_table(context, rows));
        continue;
      }
      final b = RegExp(r'^(\s*)([-*•]|\d+[.)])\s+(.*)$').firstMatch(line);
      if (b != null) {
        final indent = (b[1]!.length / 2).floor().clamp(0, 4);
        final marker = RegExp(r'^\d').hasMatch(b[2]!) ? b[2]! : '•';
        blocks.add(Padding(
          padding: EdgeInsets.only(left: 6.0 + indent * 18, top: 2, bottom: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 20, child: Text(marker, style: TextStyle(fontSize: fontSize, height: 1.5, color: Theme.of(context).colorScheme.primary))),
            Expanded(child: _rich(context, b[3]!, TextStyle(fontSize: fontSize, height: 1.5))),
          ]),
        ));
        i++;
        continue;
      }
      blocks.add(Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: _rich(context, t, TextStyle(fontSize: fontSize, height: 1.5))));
      i++;
    }
    return SelectionArea(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: blocks));
  }

  static List<String> _cells(String row) {
    var r = row.trim();
    if (r.startsWith('|')) r = r.substring(1);
    if (r.endsWith('|')) r = r.substring(0, r.length - 1);
    return r.split('|').map((c) => c.trim()).toList();
  }

  Widget _table(BuildContext context, List<List<String>> rows) {
    final p = Palette.of(context);
    final cols = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Container(
        decoration: BoxDecoration(border: Border.all(color: p.border), borderRadius: BorderRadius.circular(10)),
        clipBehavior: Clip.antiAlias,
        child: Table(
          border: TableBorder.symmetric(inside: BorderSide(color: p.border)),
          columnWidths: {for (var c = 0; c < cols; c++) c: const FlexColumnWidth()},
          children: [
            for (var r = 0; r < rows.length; r++)
              TableRow(
                decoration: BoxDecoration(color: r == 0 ? p.raised : null),
                children: [
                  for (var c = 0; c < cols; c++)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: _rich(context, c < rows[r].length ? rows[r][c] : '',
                          TextStyle(fontSize: fontSize * 0.93, height: 1.35, fontWeight: r == 0 ? FontWeight.w700 : FontWeight.w400)),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _rich(BuildContext context, String text, TextStyle base) {
    final spans = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`');
    var pos = 0;
    for (final m in re.allMatches(text)) {
      if (m.start > pos) spans.add(TextSpan(text: text.substring(pos, m.start)));
      if (m[1] != null) {
        spans.add(TextSpan(text: m[1], style: const TextStyle(fontWeight: FontWeight.w800)));
      } else {
        spans.add(TextSpan(
          text: m[2],
          style: TextStyle(fontFamily: 'Consolas', backgroundColor: Palette.of(context).raised, fontSize: base.fontSize! * 0.92),
        ));
      }
      pos = m.end;
    }
    if (pos < text.length) spans.add(TextSpan(text: text.substring(pos)));
    return Text.rich(TextSpan(style: base.copyWith(color: Theme.of(context).colorScheme.onSurface), children: spans));
  }
}
