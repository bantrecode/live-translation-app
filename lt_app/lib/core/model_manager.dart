import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'stt_worker.dart';

const _releases = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models';

/// Folders searched for models: first `models/` next to the exe (shipped with the installer, works
/// offline), then the per-user download folder.
Future<List<String>> modelRoots() async => [
      '${File(Platform.resolvedExecutable).parent.path.replaceAll(r'\', '/')}/models',
      '${(await getApplicationSupportDirectory()).path.replaceAll(r'\', '/')}/models',
    ];

/// Downloads and unpacks a Whisper model on first use. [name] is a sherpa-onnx release name such as
/// `small`, `small.en` or `distil-large-v3.5`.
class ModelManager {
  static Future<ModelPaths?> find(String name) async {
    Directory? dir;
    for (final r in await modelRoots()) {
      final d = Directory('$r/whisper-$name');
      if (d.existsSync()) {
        dir = d;
        break;
      }
    }
    final modelDir = dir;
    if (modelDir == null) return null;
    String? pick(bool Function(String) test) {
      for (final f in modelDir.listSync(recursive: true)) {
        if (f is File && test(f.path.replaceAll('\\', '/').split('/').last)) return f.path;
      }
      return null;
    }

    final enc = pick((n) => n.endsWith('encoder.int8.onnx')) ?? pick((n) => n.endsWith('encoder.onnx'));
    final dec = pick((n) => n.endsWith('decoder.int8.onnx')) ?? pick((n) => n.endsWith('decoder.onnx'));
    final tok = pick((n) => n.endsWith('tokens.txt'));
    return (enc == null || dec == null || tok == null) ? null : ModelPaths(enc, dec, tok);
  }

  static Future<ModelPaths> ensure(String name, void Function(String status) onStatus) async {
    final existing = await find(name);
    if (existing != null) return existing;

    final root = '${(await getApplicationSupportDirectory()).path}/models';
    final dir = Directory('$root/whisper-$name')..createSync(recursive: true);
    final archive = File('$root/whisper-$name.tar.bz2');

    final req = http.Request('GET', Uri.parse('$_releases/sherpa-onnx-whisper-$name.tar.bz2'));
    final res = await http.Client().send(req);
    if (res.statusCode != 200) throw Exception('Tải mô hình thất bại (HTTP ${res.statusCode})');
    final total = res.contentLength ?? 0;
    var got = 0;
    final sink = archive.openWrite();
    await for (final chunk in res.stream) {
      sink.add(chunk);
      got += chunk.length;
      if (total > 0) onStatus('Đang tải mô hình Whisper "$name": ${(got * 100 ~/ total)}%');
    }
    await sink.close();

    onStatus('Đang giải nén mô hình...');
    // Windows 10+ ships bsdtar, which handles .tar.bz2 natively
    final r = await Process.run('tar', ['-xjf', archive.path, '-C', dir.path]);
    if (r.exitCode != 0) throw Exception('Giải nén thất bại: ${r.stderr}');
    archive.deleteSync();

    final found = await find(name);
    if (found == null) throw Exception('Không tìm thấy file mô hình sau khi giải nén');
    return found;
  }
}
