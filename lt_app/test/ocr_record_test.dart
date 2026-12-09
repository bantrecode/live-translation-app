import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/data/services.dart';
import 'package:live_translation/core/engine/engine.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _FakePaths extends PathProviderPlatform {
  _FakePaths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late Engine engine;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ocr_record_test');
    PathProviderPlatform.instance = _FakePaths(tmp.path);
    engine = Engine(Settings(null));
  });

  tearDown(() {
    engine.network.dispose(); // Engine.dispose needs the offline toolkit from init(), which these tests skip
    tmp.deleteSync(recursive: true);
  });

  List<File> ocrFiles() {
    final dir = Directory('${tmp.path}/LiveTranslation');
    if (!dir.existsSync()) return [];
    return dir.listSync().whereType<File>().where((f) => f.uri.pathSegments.last.startsWith('ocr_')).toList();
  }

  test('screen text is saved as its own ocr_ record in the normal transcript format', () async {
    engine.addChatLine('Hello team', 'Xin chào cả nhóm');
    engine.addChatLine('See you at 3', 'Hẹn gặp lúc 3 giờ');
    await engine.endOcrSession();

    final files = ocrFiles();
    expect(files, hasLength(1));
    final text = files.single.readAsStringSync();
    expect(text, contains('Ô chat (OCR) (EN): Hello team'));
    expect(text, contains('Ô chat (OCR) (VI): Hẹn gặp lúc 3 giờ'));
    expect(text, startsWith('[00:00]'), reason: 'the OCR record has its own clock');
    expect(engine.lastSavedPath!.replaceAll(r'\', '/'), files.single.path.replaceAll(r'\', '/'),
        reason: 'the Records page selects it');
  });

  test('the original shows at once and the translation is filled in later, in the display and the record', () async {
    final handle = engine.addChatLine('Hello team');
    expect(engine.lines.single.original, 'Hello team');
    expect(engine.lines.single.translated, isNull, reason: 'shown before it is translated');

    engine.setChatTranslation(handle, 'Xin chào cả nhóm');
    expect(engine.lines.single.translated, 'Xin chào cả nhóm');

    await engine.endOcrSession();
    expect(ocrFiles().single.readAsStringSync(), contains('Ô chat (OCR) (VI): Xin chào cả nhóm'));
  });

  test('two scan sessions make two separate records', () async {
    engine.addChatLine('First session', 'Phiên một');
    await engine.endOcrSession();
    await Future<void>.delayed(const Duration(milliseconds: 1100)); // file names carry the second
    engine.addChatLine('Second session', 'Phiên hai');
    await engine.endOcrSession();

    final texts = ocrFiles().map((f) => f.readAsStringSync()).toList();
    expect(texts, hasLength(2));
    expect(texts.where((t) => t.contains('First session') && !t.contains('Second session')), hasLength(1));
    expect(texts.where((t) => t.contains('Second session') && !t.contains('First session')), hasLength(1));
  });

  test('ending a session with nothing scanned saves nothing', () async {
    await engine.endOcrSession();
    expect(ocrFiles(), isEmpty);
    expect(engine.lastSavedPath, isNull);
  });
}
