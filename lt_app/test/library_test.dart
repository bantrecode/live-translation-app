import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/data/library.dart';

void main() {
  late Directory root;
  const line1 = '[00:05] Người 1 (EN): We configure the VLAN on the switch';
  const line2 = '[00:05] Người 1 (VI): Chúng ta cấu hình VLAN trên switch';

  setUp(() {
    root = Directory.systemTemp.createTempSync('lt_lib_');
    Directory('${root.path}/Netgear').createSync();
    Directory('${root.path}/Dante').createSync();
    File('${root.path}/Netgear/meeting_20260101_100000.txt').writeAsStringSync('$line1\n$line2\n');
    File('${root.path}/Dante/meeting_20260102_100000.txt')
        .writeAsStringSync('[00:01] Người 1 (EN): Open Dante Controller\n[00:01] Người 1 (VI): Mở Dante Controller\n');
    File('${root.path}/meeting_20260103_100000.txt').writeAsStringSync('[00:02] Người 1 (EN): hello\n[00:02] Người 1 (VI): xin chào\n');
    File('${root.path}/Dante/terms.glossary').writeAsStringSync('dante control=Dante Controller');
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('search finds text across folders, ignoring case and accents', () {
    final hits = searchRecords(root, 'vlan');
    expect(hits.length, 1);
    expect(hits.single.folder, 'Netgear');
    expect(hits.single.snippet, contains('VLAN'));
    expect(searchRecords(root, 'cau hinh').single.folder, 'Netgear'); // "cấu hình" without accents
    expect(searchRecords(root, 'dante controller').single.folder, 'Dante');
    expect(searchRecords(root, 'switch vlan').length, 1); // every word, any order
    expect(searchRecords(root, 'khong co gi'), isEmpty);
    expect(searchRecords(root, '   '), isEmpty);
  });

  test('the glossary file is never listed or searched as a record', () {
    expect(searchRecords(root, 'dante control').length, 1);
    expect(isRecordFile(File('${root.path}/Dante/terms.glossary')), isFalse);
  });

  test('backup zips everything and restore adds only what is missing', () async {
    final zip = File('${Directory.systemTemp.path}/lt_backup_test.zip');
    final n = await backupRecords(root, zip);
    expect(n, 4);
    final fresh = Directory.systemTemp.createTempSync('lt_restore_');
    try {
      expect(await restoreRecords(zip, fresh), 4);
      expect(File('${fresh.path}/Netgear/meeting_20260101_100000.txt').readAsStringSync(), contains('VLAN'));
      expect(File('${fresh.path}/Dante/terms.glossary').existsSync(), isTrue);
      expect(await restoreRecords(zip, fresh), 0); // nothing overwritten the second time
    } finally {
      fresh.deleteSync(recursive: true);
      zip.deleteSync();
    }
  });

  test('folder glossary is read and combined after the global one', () {
    expect(readFolderGlossary(root, 'Dante'), contains('Dante Controller'));
    expect(readFolderGlossary(root, 'Netgear'), '');
    expect(readFolderGlossary(root, ''), '');
    expect(combineGlossary('a=b', 'c=d'), 'a=b\nc=d');
    expect(combineGlossary('', 'c=d'), 'c=d');
  });

  test('merging a folder labels each session and skips empty files', () {
    File('${root.path}/Netgear/meeting_20260105_100000.txt').writeAsStringSync('not a transcript');
    final merged = mergeFolder(Directory('${root.path}/Netgear'));
    expect(merged, contains('=== Buổi meeting_20260101_100000 ==='));
    expect(merged, contains('VLAN'));
    expect(merged, isNot(contains('20260105')));
  });
}
