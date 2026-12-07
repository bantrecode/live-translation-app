// ignore_for_file: avoid_print
// Stress check of the offline translator via the router. Run: flutter test test/offline_stress_dev_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/ai/local_ai.dart';
import 'package:live_translation/core/translate/translate_router.dart';

const sentences = [
  'Welcome to this comprehensive course on the netgear engage controller.',
  'Focusing on installing the software, navigating the engage user interface and configuring your network.',
  'Engage is your new best friend in networking so let us go ahead and make some introductions.',
  'From network configuration and management in a virtual environment to installations as a free portable app.',
  'The controller automatically detects all the switches permitting effortless firmware upgrades.',
];

void main() {
  slowStartTests();
  test('offline translator under burst load', () async {
  final ai = LocalAi(['d:/live translation app/offline_models']);
  var onlineCalls = 0;
  final router = TranslateRouter(ai, (t, f, to) async {
    onlineCalls++;
    throw Exception('should not be called in offline mode');
  });
  var bad = 0;
  for (var round = 1; round <= 5; round++) {
    final sw = Stopwatch()..start();
    // burst like a live lecture: 8 lines at once, offline only
    final res = await Future.wait([
      for (var i = 0; i < 8; i++)
        router
            .translate('${sentences[i % sentences.length]} ($round.$i)', 'en', 'vi', offlineOnly: true)
            .timeout(const Duration(seconds: 100))
            .then((r) => r, onError: (Object e) => 'ERR $e')
    ]);
    for (final r in res) {
      if (r.startsWith('ERR')) bad++;
    }
    print('round $round: ${sw.elapsedMilliseconds} ms, engine=${router.lastEngine}, sample="${res.first}"');
  }
  print('errors: $bad, online calls in offline mode: $onlineCalls');
  ai.dispose();
  expect(bad, 0);
  expect(onlineCalls, 0);
  }, timeout: const Timeout(Duration(minutes: 10)));
}

void slowStartTests() {
  test('a translator start that times out is retried, not poisoned', () async {
    final ai = LocalAi(['d:/live translation app/offline_models'], translatorStartTimeout: const Duration(milliseconds: 300));
    final router = TranslateRouter(ai, (t, f, to) async => throw Exception('offline'));
    await expectLater(router.translate('Hello everyone', 'en', 'vi', offlineOnly: true), throwsException);
    // a second translator with a normal timeout on the same files must work (and so must a retry)
    ai.dispose();
    final ok = LocalAi(['d:/live translation app/offline_models']);
    final r = TranslateRouter(ok, (t, f, to) async => throw Exception('offline'));
    expect(await r.translate('Hello everyone', 'en', 'vi', offlineOnly: true), isNotEmpty);
    ok.dispose();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('same translator instance recovers after a failed (timed-out) start', () async {
    final t = LocalTranslator(['d:/live translation app/offline_models'], startTimeout: const Duration(milliseconds: 200));
    await expectLater(t.translate('Hello everyone', 'en', 'vi'), throwsA(isA<Exception>()));
    t.startTimeout = const Duration(seconds: 120); // the slow disk / antivirus scan is over
    final r = await t.translate('Hello again', 'en', 'vi');
    expect(r, isNotEmpty);
    t.dispose();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
