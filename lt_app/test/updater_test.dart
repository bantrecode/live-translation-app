import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/system/updater.dart';
import 'package:live_translation/ui/widgets/update_card.dart';

import 'support/fake_github.dart';

void main() {
  // flutter_test answers every HTTP request with 400; these tests talk to a local fake server instead
  setUpAll(() => HttpOverrides.global = null);

  group('version logic', () {
    test('compares numerically, not as text', () {
      expect(compareVersions('v1.10.0', '1.9.0'), greaterThan(0));
      expect(compareVersions('1.4.0', 'v1.4.0+3'), 0);
      expect(compareVersions('1.4.0', '1.4.1'), lessThan(0));
      expect(compareVersions('2.0', '1.9.9'), greaterThan(0));
    });

    test('picks the right asset per platform and CPU', () {
      final assets = <Map<String, dynamic>>[
        {'name': 'LiveTranslation_Setup_v2.0.0.exe'},
        {'name': 'LiveTranslation_v2.0.0_Portable.zip'},
        {'name': 'LiveTranslation_v2.0.0_arm64-v8a.apk'},
        {'name': 'LiveTranslation_v2.0.0_armeabi-v7a.apk'},
      ];
      expect(pickAsset(assets, 'windows', '')!['name'], contains('Setup'));
      expect(pickAsset(assets, 'android', 'armeabi-v7a')!['name'], contains('armeabi'));
      expect(pickAsset(assets, 'android', '')!['name'], contains('arm64'));
      final both = [
        {'name': 'LiveTranslation_Setup_v1.5.0.exe'},
        {'name': 'LiveTranslation_Setup_v1.5.0_Lite.exe'},
      ];
      expect(pickAsset(both, 'windows', '')!['name'], contains('Lite'));
      expect(pickAsset([{'name': 'notes.txt'}], 'windows', ''), isNull);
    });

    test('ignores drafts and prereleases', () {
      final base = <String, dynamic>{
        'tag_name': 'v9.0.0',
        'assets': [
          {'name': 'x_Setup.exe', 'browser_download_url': 'u'}
        ]
      };
      expect(parseRelease({...base, 'prerelease': true}, '1.0.0', platform: 'windows'), isNull);
      expect(parseRelease({...base, 'draft': true}, '1.0.0', platform: 'windows'), isNull);
      expect(parseRelease(base, '1.0.0', platform: 'windows'), isNotNull);
    });
  });

  group('against a fake GitHub server', () {
    late FakeGithub gh;
    late Directory tmp;
    final payload = List<int>.generate(200000, (i) => i % 251);

    setUp(() async {
      gh = await FakeGithub(latestTag: 'v1.5.0', assetBytes: payload).start();
      tmp = Directory.systemTemp.createTempSync('lt_update_');
    });
    tearDown(() async {
      await gh.stop();
      tmp.deleteSync(recursive: true);
    });

    Updater up() => Updater(apiBase: gh.base);

    test('finds a newer release and downloads it intact with progress', () async {
      final u = (await up().check('1.4.0', platform: 'windows'))!;
      expect(u.version, '1.5.0');
      expect(u.assetName, 'LiveTranslation_Setup_v1.5.0.exe');
      expect(u.notes, contains('1.5.0'));
      final seen = <double>[];
      final f = await up().download(u, '${tmp.path}/${u.assetName}', onProgress: seen.add);
      expect(f.readAsBytesSync(), payload);
      expect(seen.last, 1.0);
      expect(File('${f.path}.part').existsSync(), isFalse);
    });

    test('a matching .sha256 lets the download through', () async {
      gh.sha256Text = '${sha256.convert(payload)}  LiveTranslation_Setup_v1.5.0.exe';
      final u = (await up().check('1.4.0', platform: 'windows'))!;
      expect(u.sha256Url, isNotEmpty);
      final f = await up().download(u, '${tmp.path}/${u.assetName}');
      expect(f.existsSync(), isTrue);
    });

    test('a wrong .sha256 rejects the file and leaves nothing behind', () async {
      gh.sha256Text = '${'0' * 64}  x.exe';
      final u = (await up().check('1.4.0', platform: 'windows'))!;
      final dest = '${tmp.path}/${u.assetName}';
      await expectLater(up().download(u, dest), throwsA(isA<HttpException>()));
      expect(File(dest).existsSync(), isFalse);
      expect(File('$dest.part').existsSync(), isFalse);
    });

    test('same or older version means no update', () async {
      expect(await up().check('1.5.0', platform: 'windows'), isNull);
      expect(await up().check('1.6.0', platform: 'windows'), isNull);
    });

    test('no release published yet is not an error', () async {
      gh.latestTag = null;
      expect(await up().check('1.4.0', platform: 'windows'), isNull);
    });

    test('server error is reported, not mistaken for up-to-date', () async {
      gh.status = 403; // GitHub rate limit
      expect(() => up().check('1.4.0', platform: 'windows'), throwsA(isA<HttpException>()));
    });

    test('a cut download leaves no installer behind', () async {
      gh.truncate = true;
      final u = (await up().check('1.4.0', platform: 'windows'))!;
      final dest = '${tmp.path}/${u.assetName}';
      await expectLater(up().download(u, dest), throwsA(anything));
      expect(File(dest).existsSync(), isFalse);
      expect(File('$dest.part').existsSync(), isFalse);
    });

    test('server unreachable is reported', () async {
      final dead = Updater(apiBase: 'http://127.0.0.1:1');
      await expectLater(dead.check('1.4.0', platform: 'windows'), throwsA(anything));
    });

    testWidgets('card: check, new version, download, installer runs and app exits', (tester) async {
      File? ran;
      var exited = false;
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: UpdateCard(
              updater: up(),
              currentVersion: '1.4.0',
              installer: (f) async => ran = f,
              exitApp: () => exited = true,
            ),
          ),
        ));
        await tester.pump();
        await tester.tap(find.text('Kiểm tra cập nhật'));
        await _until(tester, () => find.text('Có bản mới 1.5.0').evaluate().isNotEmpty);
        await tester.pump();
        expect(find.text('Có bản mới 1.5.0'), findsOneWidget);

        await tester.tap(find.text('Tải và cài đặt'));
        await _until(tester, () => exited);
        await tester.pump();
      });
      expect(ran, isNotNull);
      expect(ran!.readAsBytesSync(), payload);
      expect(exited, isTrue);
      ran!.deleteSync();
    });

    testWidgets('card: both buttons fit on a 360 dp wide phone (no overflow)', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: Padding(padding: const EdgeInsets.all(20), child: UpdateCard(updater: up(), currentVersion: '1.4.0'))),
        ));
        await tester.pump();
        await tester.tap(find.text('Kiểm tra cập nhật'));
        await _until(tester, () => find.text('Có bản mới 1.5.0').evaluate().isNotEmpty);
        await tester.pump();
        expect(find.text('Có bản mới 1.5.0'), findsOneWidget);
        expect(find.text('Kiểm tra cập nhật'), findsOneWidget);
      });
      expect(tester.takeException(), isNull);
    });

    testWidgets('card: says latest when up to date, error when offline', (tester) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: UpdateCard(updater: up(), currentVersion: '1.5.0'))));
        await tester.pump();
        await tester.tap(find.text('Kiểm tra cập nhật'));
        await _until(tester, () => find.text('Bạn đang dùng bản mới nhất.').evaluate().isNotEmpty);
        await tester.pump();
        expect(find.text('Bạn đang dùng bản mới nhất.'), findsOneWidget);

        await gh.stop();
        await tester.tap(find.text('Kiểm tra cập nhật'));
        await _until(tester, () => find.textContaining('Không kiểm tra được').evaluate().isNotEmpty);
        await tester.pump();
        expect(find.textContaining('Không kiểm tra được'), findsOneWidget);
        gh = await FakeGithub().start(); // so tearDown has something to stop
      });
    });
  });
}

/// Waits (real time) until [done] holds, so the test does not depend on how busy the machine is.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await tester.pump();
  }
}
