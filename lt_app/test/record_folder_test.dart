import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/engine/engine.dart';

void main() {
  test('folder names cannot escape the records directory', () {
    expect(safeFolderName('Netgear'), 'Netgear');
    expect(safeFolderName('Dante / bài 1'), 'Dante _ bài 1');
    expect(safeFolderName(r'..\..\Windows'), '.._.._Windows');
    expect(safeFolderName('  '), '');
  });
}
