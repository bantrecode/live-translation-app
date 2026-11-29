import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/ai/ai_router.dart';
import 'package:live_translation/core/ai/local_ai.dart';
import 'package:live_translation/core/system/network_status.dart';
import 'package:live_translation/core/translate/translate_router.dart';

void main() {
  final noLocal = LocalAi(['/nonexistent']);

  test('online result is used when the connection works', () async {
    final r = TranslateRouter(noLocal, (t, f, to) async => 'vi:$t');
    expect(await r.translate('hi', 'en', 'vi'), 'vi:hi');
    expect(r.lastEngine, 'online');
  });

  test('online failure without an offline model is reported, not hidden', () async {
    final r = TranslateRouter(noLocal, (t, f, to) async => throw Exception('no internet'));
    expect(() => r.translate('hi', 'en', 'vi'), throwsException);
  });

  test('offline-only mode never calls the online translator', () async {
    var calls = 0;
    final r = TranslateRouter(noLocal, (t, f, to) async {
      calls++;
      return 'x';
    });
    await expectLater(r.translate('hi', 'en', 'vi', offlineOnly: true), throwsException);
    expect(calls, 0);
  });

  networkTests();

  test('chunkTranscript keeps lines whole and respects the size limit', () {
    final text = List.generate(10, (i) => 'line number $i with some words').join('\n');
    final chunks = chunkTranscript(text, 80);
    expect(chunks.length, greaterThan(1));
    expect(chunks.every((c) => c.length <= 80 + 40), isTrue);
    expect(chunks.join().replaceAll('\n', ''), text.replaceAll('\n', ''));
  });
}

class _FakeTranslator extends LocalTranslator {
  _FakeTranslator() : super(const []);
  @override
  bool get available => true;
  @override
  Future<String> translate(String text, String from, String to) async => 'local:$text';
}

class _FakeAi implements LocalAi {
  @override
  final translator = _FakeTranslator();
  @override
  final llm = LocalLlm(const []);
  @override
  void dispose() {}
}

void networkTests() {
  test('while the device is offline the router goes straight to the local model', () async {
    var onlineCalls = 0;
    final r = TranslateRouter(_FakeAi(), (t, f, to) async {
      onlineCalls++;
      return 'online:$t';
    }, isOnline: () => false);
    expect(await r.translate('hi', 'en', 'vi'), 'local:hi');
    expect(r.lastEngine, 'local');
    expect(onlineCalls, 0);
  });

  test('an online failure falls back to local, notifies the network check and cools down', () async {
    var failures = 0;
    var onlineCalls = 0;
    final r = TranslateRouter(_FakeAi(), (t, f, to) async {
      onlineCalls++;
      throw Exception('boom');
    }, onOnlineFailure: () => failures++);
    expect(await r.translate('a', 'en', 'vi'), 'local:a');
    expect(await r.translate('b', 'en', 'vi'), 'local:b'); // cooldown: online not retried
    expect(failures, 1);
    expect(onlineCalls, 1);
  });

  test('online is used again once the cooldown has passed and the network is back', () async {
    var online = false;
    final r = TranslateRouter(_FakeAi(), (t, f, to) async => 'online:$t',
        isOnline: () => online, cooldown: Duration.zero);
    expect(await r.translate('a', 'en', 'vi'), 'local:a');
    online = true;
    expect(await r.translate('b', 'en', 'vi'), 'online:b');
  });

  test('NetworkStatus publishes the probe result and recovers after a reported failure', () async {
    var reachable = true;
    final n = NetworkStatus(probe: () async => reachable);
    await n.check();
    expect(n.online.value, isTrue);
    reachable = false;
    await n.check();
    expect(n.online.value, isFalse);
    reachable = true;
    n.reportFailure(); // immediately offline, then verified
    expect(n.online.value, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(n.online.value, isTrue);
    n.dispose();
  });
}
