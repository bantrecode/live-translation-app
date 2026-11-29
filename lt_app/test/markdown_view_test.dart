import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/ui/theme/theme.dart';
import 'package:live_translation/ui/widgets/markdown_view.dart';

void main() {
  testWidgets('renders headings, bold, lists and tables without errors', (tester) async {
    const md = '''
# Tiêu đề lớn

## 1. Mục
- **Chủ đề:** Giải pháp `MXA920`
  - ý con
1. Bước một
---
| Thuật ngữ | Giải thích |
|---|---|
| **PTZ** | Pan Tilt Zoom |
| thiếu cột |

Đoạn văn thường.
''';
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: const Scaffold(body: SingleChildScrollView(child: MarkdownView(md))),
    ));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Tiêu đề lớn', findRichText: true), findsOneWidget);
    expect(find.textContaining('Pan Tilt Zoom', findRichText: true), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
  });
}
