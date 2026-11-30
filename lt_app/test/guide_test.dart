import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/ui/pages/guide_page.dart';
import 'package:live_translation/ui/theme/theme.dart';

void main() {
  for (final b in [Brightness.light, Brightness.dark]) {
    testWidgets('guide renders and opens a topic ($b)', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var opened = false;
      await tester.pumpWidget(MaterialApp(theme: buildTheme(b), home: Scaffold(body: GuidePage(onOpenSettings: () => opened = true))));
      expect(find.text('Bắt đầu nhanh trong 4 bước'), findsOneWidget);
      expect(find.text('Gom bản ghi vào thư mục (ví dụ Netgear, Dante)'), findsOneWidget);
      await tester.tap(find.text('Gom bản ghi vào thư mục (ví dụ Netgear, Dante)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Thư mục mới…'), findsOneWidget);
      await tester.tap(find.text('Cập nhật bản mới'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mở Cài đặt'));
      expect(opened, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
