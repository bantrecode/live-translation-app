// ignore_for_file: avoid_print
// Dev check of the real worker classes (run from the Release folder so the DLLs are found):
//   dart compile exe tool/pipeline_check.dart -o build/windows/x64/runner/Release/pipeline_check.exe
// then:  pipeline_check.exe <offline_models dir> <vi.wav> <en.wav>
import 'dart:io';
import 'dart:typed_data';

import 'package:live_translation/core/stt/draft_worker.dart';
import 'package:live_translation/core/stt/lang_id_worker.dart';
import 'package:live_translation/core/stt/stt_worker.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

String find(Directory d, String prefix, String ext) => d
    .listSync(recursive: true)
    .whereType<File>()
    .firstWhere((f) {
      final n = f.uri.pathSegments.last;
      return n.startsWith(prefix) && n.endsWith(ext);
    })
    .path;

Int16List pcm(String wav) {
  final w = sherpa.readWave(wav);
  return Int16List.fromList([for (final s in w.samples) (s * 32767).round().clamp(-32768, 32767)]);
}

Future<void> main(List<String> a) async {
  sherpa.initBindings(File(Platform.resolvedExecutable).parent.path.replaceAll(r'\', '/'));
  final root = Directory(a[0]);
  final vi = Directory('${root.path}/vi-zipformer/sherpa-onnx-zipformer-vi-int8-2025-04-20');
  final paths = ModelPaths(find(vi, 'encoder', '.onnx'), find(vi, 'decoder', '.onnx'), find(vi, 'tokens', '.txt'),
      joiner: find(vi, 'joiner', '.onnx'));
  final viW = await SttWorker.start(paths, threads: 2);
  final en = Directory('${root.path}/streaming-zipformer-en-large');
  final enW = await DraftWorker.start(
      StreamingPaths(find(en, 'encoder', '.int8.onnx'), find(en, 'decoder', '.int8.onnx'), find(en, 'joiner', '.int8.onnx'),
          find(en, 'tokens', '.txt'), modelType: 'zipformer2'),
      threads: 2);
  final tiny = Directory('${Platform.environment['APPDATA']}/com.example/live_translation/models/whisper-tiny');
  final lid = await LangIdWorker.start(
      ModelPaths(find(tiny, 'tiny-encoder', '.int8.onnx'), find(tiny, 'tiny-decoder', '.int8.onnx'), find(tiny, 'tiny-tokens', '.txt')));
  for (final f in a.skip(1)) {
    final x = pcm(f);
    final sw = Stopwatch()..start();
    final v = viW.transcribe('vi', x);
    enW.feed(x);
    final e = enW.finish();
    final l = lid.detect(x);
    final vt = (await v).text, vms = sw.elapsedMilliseconds;
    final et = await e, ems = sw.elapsedMilliseconds;
    final lt = await l;
    print('${f.split('/').last}: total ${sw.elapsedMilliseconds} ms (vi $vms, en $ems) lid=$lt\n  VI: $vt\n  EN: $et');
  }
  exit(0);
}
