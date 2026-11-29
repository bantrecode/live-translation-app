// ignore_for_file: avoid_print
// Dev check of the offline translator + router (no UI). usage: dart run tool/local_ai_check.dart <models-root>
import 'package:live_translation/core/ai/local_ai.dart';
import 'package:live_translation/core/translate/translate_router.dart';

Future<void> main(List<String> a) async {
  final ai = LocalAi([a[0]]);
  print('translator available: ${ai.translator.available}, llm available: ${ai.llm.available} (${ai.llm.modelName})');
  var sw = Stopwatch()..start();
  print(await ai.translator.translate('Let us take this offline and circle back on Monday.', 'en', 'vi'));
  print('first call (incl. start): ${sw.elapsedMilliseconds} ms');
  sw
    ..reset()
    ..start();
  print(await ai.translator.translate('Kubernetes cluster is having the high latency issue in the prod environment.', 'en', 'vi'));
  print(await ai.translator.translate('Tôi nghĩ chúng ta nên chọn phương án thứ hai.', 'vi', 'en'));
  print('next two calls: ${sw.elapsedMilliseconds} ms');

  // router: online works -> online; online fails -> local and stays local during the cooldown
  var onlineCalls = 0;
  var fail = false;
  final router = TranslateRouter(ai, (t, f, to) async {
    onlineCalls++;
    if (fail) throw Exception('no internet');
    return 'ONLINE:$t';
  });
  print('${await router.translate('hello', 'en', 'vi')} [${router.lastEngine}]');
  fail = true;
  print('${await router.translate('good morning everyone', 'en', 'vi')} [${router.lastEngine}]');
  final before = onlineCalls;
  print('${await router.translate('thank you', 'en', 'vi')} [${router.lastEngine}] (online tried again: ${onlineCalls != before})');
  print('${await router.translate('thank you', 'en', 'vi', offlineOnly: true)} [${router.lastEngine}] (offlineOnly)');
  ai.dispose();
}
