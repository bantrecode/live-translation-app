// ignore_for_file: avoid_print
// Dev check of the Gemini helpers against the real API. usage: dart run tool/gemini_check.dart <apikey>
import 'package:live_translation/core/ai/gemini.dart';

Future<void> main(List<String> a) async {
  final key = a[0];
  final sw = Stopwatch()..start();
  final ranked = await GeminiModels.ranked(key);
  print('model list fetched in ${sw.elapsedMilliseconds} ms, ${ranked.length} usable; best: ${ranked.take(5).toList()}');
  sw
    ..reset()
    ..start();
  final r = await refineLines(key, geminiAuto, [
    RefineItem(0, 'So today we will discuss about the sprint plan and the dead line for the relies.',
        'Vậy hôm nay chúng ta sẽ thảo luận về kế hoạch chạy nước rút và đường chết cho các mối quan hệ.'),
  ]);
  print('refine (auto) took ${sw.elapsed.inSeconds}s using ${GeminiModels.lastUsed}');
  r.forEach((id, v) => print('$id: ${v.original} -> ${v.translation}'));
  sw
    ..reset()
    ..start();
  final s = await geminiGenerate(key, 'gemini-2.5-flash', 'Trả lời một câu: 2+2 bằng mấy?');
  print('retired pinned name still works via fallback in ${sw.elapsed.inSeconds}s using ${GeminiModels.lastUsed}: $s');
}
