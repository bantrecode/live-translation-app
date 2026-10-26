import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'path_helper.dart';
import 'stt_worker.dart';

export 'path_helper.dart' show modelRoots;

const _releases = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models';

/// Downloads and unpacks a Whisper model on first use. [name] is a sherpa-onnx release name such as
/// `tiny`, `base`, `small`, `small.en` or `distil-large-v3.5`.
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

  static Future<void> _extractTarBz2(File archiveFile, Directory destDir) async {
    // On Windows, bsdtar is built-in and significantly faster
    if (Platform.isWindows) {
      try {
        final r = await Process.run('tar', ['-xjf', archiveFile.path, '-C', destDir.path]);
        if (r.exitCode == 0) return;
      } catch (_) {}
    }

    // Pure Dart extraction using `archive` package:
    // Fully cross-platform, works natively on Android, iOS, Windows, Linux, macOS
    final archivePath = archiveFile.path;
    final destPath = destDir.path;
    await Isolate.run(() {
      final bytes = File(archivePath).readAsBytesSync();
      final tarBytes = BZip2Decoder().decodeBytes(bytes);
      final tarArchive = TarDecoder().decodeBytes(tarBytes);
      for (final file in tarArchive) {
        final outPath = '$destPath/${file.name}';
        if (file.isFile) {
          final outFile = File(outPath);
          outFile.parent.createSync(recursive: true);
          outFile.writeAsBytesSync(file.content as List<int>);
        } else {
          Directory(outPath).createSync(recursive: true);
        }
      }
    });
  }

  static Future<ModelPaths> ensure(String name, void Function(String status, [double? progress]) onStatus) async {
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
      final percent = total > 0 ? (got * 100 ~/ total) : 0;
      final progress = total > 0 ? (got / total) : null;
      final mbGot = (got / (1024 * 1024)).toStringAsFixed(1);
      final mbTotal = total > 0 ? (total / (1024 * 1024)).toStringAsFixed(1) : '?';
      onStatus('Đang tải mô hình Whisper "$name": $percent% ($mbGot / $mbTotal MB)', progress);
    }
    await sink.close();

    onStatus('Đang giải nén mô hình Whisper "$name"...', null);
    await _extractTarBz2(archive, dir);
    if (archive.existsSync()) {
      archive.deleteSync();
    }

    final found = await find(name);
    if (found == null) throw Exception('Không tìm thấy file mô hình sau khi giải nén');
    return found;
  }
}
