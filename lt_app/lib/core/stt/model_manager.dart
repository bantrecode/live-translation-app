import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../system/path_helper.dart';
import 'draft_worker.dart';
import 'stt_worker.dart';

export '../system/path_helper.dart' show modelRoots;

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

  // ---- offline EN<->VI translator pack (lt_translator.exe + envit5), published as a release asset ----
  static const translatorPackUrl =
      'https://github.com/bantrecode/live-translation-app/releases/latest/download/LiveTranslation_Translator_Pack.zip';

  static Future<bool> hasTranslator() async {
    for (final r in await modelRoots()) {
      if (File('$r/translator/lt_translator.exe').existsSync() && File('$r/envit5/model.bin').existsSync()) return true;
    }
    return false;
  }

  /// Downloads the offline translator pack (Windows only) into the per-user models folder, so the Lite
  /// build can translate without internet. The zip holds `translator/` and `envit5/`.
  static Future<void> ensureTranslator(void Function(String status, [double? progress]) onStatus) async {
    if (await hasTranslator()) return;
    final root = '${(await getApplicationSupportDirectory()).path}/models';
    Directory(root).createSync(recursive: true);
    final archive = File('$root/translator_pack.zip');
    final res = await http.Client().send(http.Request('GET', Uri.parse(translatorPackUrl)));
    if (res.statusCode != 200) throw Exception('Tải bộ dịch offline thất bại (HTTP ${res.statusCode})');
    final total = res.contentLength ?? 0;
    var got = 0;
    final sink = archive.openWrite();
    try {
      await for (final c in res.stream) {
        sink.add(c);
        got += c.length;
        onStatus('Đang tải bộ dịch offline: ${(got / 1048576).toStringAsFixed(0)}'
            '${total > 0 ? ' / ${(total / 1048576).toStringAsFixed(0)}' : ''} MB', total > 0 ? got / total : null);
      }
    } finally {
      await sink.close();
    }
    onStatus('Đang giải nén bộ dịch offline...', null);
    var ok = false;
    try {
      final r = await Process.run('tar', ['-xf', archive.path, '-C', root]);
      ok = r.exitCode == 0;
    } catch (_) {}
    if (!ok) {
      await Isolate.run(() {
        final zip = ZipDecoder().decodeBytes(File(archive.path).readAsBytesSync());
        for (final f in zip) {
          final out = '$root/${f.name}';
          if (f.isFile) {
            File(out)
              ..parent.createSync(recursive: true)
              ..writeAsBytesSync(f.content as List<int>);
          } else {
            Directory(out).createSync(recursive: true);
          }
        }
      });
    }
    try {
      archive.deleteSync();
    } catch (_) {}
    if (!await hasTranslator()) throw Exception('Gói bộ dịch không đầy đủ sau khi giải nén');
  }

  // ---- speaker voice-embedding model (~26 MB) ----
  static const _speakerFile = 'wespeaker_en_voxceleb_resnet34.onnx';

  static Future<String?> findSpeaker() async {
    for (final r in await modelRoots()) {
      final f = File('$r/speaker-embedding/$_speakerFile');
      if (f.existsSync() && f.lengthSync() > 1000000) return f.path;
    }
    return null;
  }

  static Future<String> ensureSpeaker(void Function(String status, [double? progress]) onStatus) async {
    final existing = await findSpeaker();
    if (existing != null) return existing;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/models/speaker-embedding')
      ..createSync(recursive: true);
    final target = File('${dir.path}/$_speakerFile');
    final res = await http.Client().send(http.Request(
        'GET', Uri.parse('https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/$_speakerFile')));
    if (res.statusCode != 200) throw Exception('Tải mô hình người nói thất bại (HTTP ${res.statusCode})');
    final total = res.contentLength ?? 0;
    var got = 0;
    final sink = target.openWrite();
    await for (final c in res.stream) {
      sink.add(c);
      got += c.length;
      onStatus('Đang tải mô hình nhận diện người nói: ${(got / 1048576).toStringAsFixed(0)} MB', total > 0 ? got / total : null);
    }
    await sink.close();
    return target.path;
  }

  // ---- fast Vietnamese recogniser (offline zipformer transducer, ~60 MB, ~50 ms per sentence) ----
  static const _viDir = 'vi-zipformer';
  static const _viFile = 'sherpa-onnx-zipformer-vi-int8-2025-04-20';

  static Future<ModelPaths?> findVietnamese() async {
    for (final r in await modelRoots()) {
      final d = Directory('$r/$_viDir');
      if (!d.existsSync()) continue;
      String? pick(String prefix, String ext) {
        for (final f in d.listSync(recursive: true)) {
          if (f is! File) continue;
          final n = f.path.replaceAll(r'\', '/').split('/').last;
          if (n.startsWith(prefix) && n.endsWith(ext)) return f.path;
        }
        return null;
      }

      final enc = pick('encoder', '.onnx'), dec = pick('decoder', '.onnx'), join = pick('joiner', '.onnx'), tok = pick('tokens', '.txt');
      if (enc != null && dec != null && join != null && tok != null) return ModelPaths(enc, dec, tok, joiner: join);
    }
    return null;
  }

  static Future<ModelPaths> ensureVietnamese(void Function(String status, [double? progress]) onStatus) async {
    final existing = await findVietnamese();
    if (existing != null) return existing;
    final root = '${(await getApplicationSupportDirectory()).path}/models';
    final dir = Directory('$root/$_viDir')..createSync(recursive: true);
    final archive = File('$root/$_viDir.tar.bz2');
    final res = await http.Client().send(http.Request('GET', Uri.parse('$_releases/$_viFile.tar.bz2')));
    if (res.statusCode != 200) throw Exception('Tải mô hình tiếng Việt thất bại (HTTP ${res.statusCode})');
    final total = res.contentLength ?? 0;
    var got = 0;
    final sink = archive.openWrite();
    await for (final c in res.stream) {
      sink.add(c);
      got += c.length;
      onStatus('Đang tải mô hình tiếng Việt nhanh (một lần, ~60 MB): ${(got / 1048576).toStringAsFixed(0)} MB', total > 0 ? got / total : null);
    }
    await sink.close();
    onStatus('Đang giải nén mô hình tiếng Việt...', null);
    await _extractTarBz2(archive, dir);
    if (archive.existsSync()) archive.deleteSync();
    final found = await findVietnamese();
    if (found == null) throw Exception('Không tìm thấy mô hình tiếng Việt sau khi giải nén');
    return found;
  }

  // ---- streaming (live draft) models ----
  static const _smallStream = (dir: 'streaming-zipformer-en', file: 'sherpa-onnx-streaming-zipformer-en-20M-2023-02-17', type: 'zipformer', mb: 120);
  static const _largeStream = (dir: 'streaming-zipformer-en-large', file: 'sherpa-onnx-streaming-zipformer-en-2023-06-26', type: 'zipformer2', mb: 310);

  static Future<StreamingPaths?> _findStream(({String dir, String file, String type, int mb}) m) async {
    for (final r in await modelRoots()) {
      final d = Directory('$r/${m.dir}');
      if (!d.existsSync()) continue;
      String? pick(String prefix) {
        String? plain;
        for (final f in d.listSync(recursive: true)) {
          if (f is! File) continue;
          final n = f.path.replaceAll(r'\', '/').split('/').last;
          if (!n.startsWith(prefix) || !n.endsWith('.onnx')) continue;
          if (n.contains('.int8.')) return f.path;
          plain = f.path;
        }
        return plain;
      }

      String? tokens;
      for (final f in d.listSync(recursive: true)) {
        if (f is File && f.path.endsWith('tokens.txt')) tokens = f.path;
      }
      final enc = pick('encoder'), dec = pick('decoder'), join = pick('joiner');
      if (enc != null && dec != null && join != null && tokens != null) {
        return StreamingPaths(enc, dec, join, tokens, modelType: m.type);
      }
    }
    return null;
  }

  static Future<StreamingPaths?> findStreaming({bool accurate = true}) async =>
      (accurate ? await _findStream(_largeStream) : null) ?? await _findStream(_smallStream);

  /// Streaming English model for the live draft. [accurate] prefers the larger model (downloaded once);
  /// if that download fails the small one is used.
  static Future<StreamingPaths> ensureStreaming(void Function(String status, [double? progress]) onStatus,
      {bool accurate = true}) async {
    final existing = await findStreaming(accurate: accurate);
    if (existing != null) return existing;
    if (accurate) {
      try {
        return await _downloadStream(_largeStream, onStatus);
      } catch (_) {
        final small = await findStreaming(accurate: false);
        if (small != null) return small;
      }
    }
    return _downloadStream(_smallStream, onStatus);
  }

  static Future<StreamingPaths> _downloadStream(
      ({String dir, String file, String type, int mb}) m, void Function(String status, [double? progress]) onStatus) async {
    final root = '${(await getApplicationSupportDirectory()).path}/models';
    final dir = Directory('$root/${m.dir}')..createSync(recursive: true);
    final archive = File('$root/${m.dir}.tar.bz2');
    final res = await http.Client().send(http.Request('GET', Uri.parse('$_releases/${m.file}.tar.bz2')));
    if (res.statusCode != 200) throw Exception('Tải mô hình streaming thất bại (HTTP ${res.statusCode})');
    final total = res.contentLength ?? 0;
    var got = 0;
    final sink = archive.openWrite();
    await for (final chunk in res.stream) {
      sink.add(chunk);
      got += chunk.length;
      onStatus('Đang tải mô hình nhận diện nhanh (một lần, ~${m.mb} MB): ${(got / 1048576).toStringAsFixed(0)} MB',
          total > 0 ? got / total : null);
    }
    await sink.close();
    onStatus('Đang giải nén mô hình nhận diện nhanh...', null);
    await _extractTarBz2(archive, dir);
    if (archive.existsSync()) archive.deleteSync();
    final found = await _findStream(m);
    if (found == null) {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
      throw Exception('Không tìm thấy mô hình streaming sau khi giải nén');
    }
    return found;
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
