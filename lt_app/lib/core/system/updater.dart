import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// A published release that is newer than the running app.
class UpdateInfo {
  UpdateInfo({required this.version, required this.notes, required this.assetName, required this.assetUrl, required this.pageUrl, this.size = 0, this.sha256Url = ''});
  final String version;
  final String notes;
  final String assetName;
  final String assetUrl;
  final String pageUrl;
  final int size;
  final String sha256Url; // optional `<file>.sha256` published next to the installer
}

/// Checks GitHub Releases for a newer version and downloads the installer for this platform.
class Updater {
  Updater({
    this.repo = 'bantrecode/live-translation-app',
    this.apiBase = 'https://api.github.com',
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String repo;
  final String apiBase; // overridable so tests can point at a local fake server
  final http.Client _client;

  /// Returns the newer release, or null when the app is already up to date.
  /// Throws on network/HTTP errors so the UI can tell "no update" apart from "could not check".
  Future<UpdateInfo?> check(String currentVersion, {String? platform, String? abi}) async {
    final res = await _client
        .get(Uri.parse('$apiBase/repos/$repo/releases/latest'), headers: {'Accept': 'application/vnd.github+json'})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 404) return null; // no release published yet
    if (res.statusCode != 200) throw HttpException('GitHub trả về mã ${res.statusCode}');
    return parseRelease(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>, currentVersion,
        platform: platform ?? (Platform.isAndroid ? 'android' : 'windows'), abi: abi ?? currentAbi());
  }

  /// Streams the asset into [dest]; [onProgress] gets 0..1 (or -1 if the size is unknown).
  /// The file is written under a temp name and renamed at the end, so a cut connection never leaves a
  /// half-downloaded installer that looks complete.
  Future<File> download(UpdateInfo u, String dest, {void Function(double)? onProgress}) async {
    final req = http.Request('GET', Uri.parse(u.assetUrl));
    final res = await _client.send(req).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw HttpException('Tải thất bại (mã ${res.statusCode})');
    final total = res.contentLength ?? u.size;
    final tmp = File('$dest.part');
    final sink = tmp.openWrite();
    var got = 0;
    try {
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        onProgress?.call(total > 0 ? got / total : -1);
      }
      await sink.close();
    } catch (_) {
      await sink.close().catchError((_) {});
      if (tmp.existsSync()) tmp.deleteSync();
      rethrow;
    }
    if (total > 0 && got != total) {
      tmp.deleteSync();
      throw const HttpException('Tải không đủ dung lượng, thử lại');
    }
    if (u.sha256Url.isNotEmpty) {
      final expected = await _expectedHash(u.sha256Url);
      if (expected != null) {
        final actual = (await sha256.bind(tmp.openRead()).first).toString();
        if (actual != expected) {
          tmp.deleteSync();
          throw const HttpException('File tải về không khớp mã kiểm tra (có thể bị lỗi hoặc bị sửa), đã huỷ cài đặt');
        }
      }
    }
    final f = File(dest);
    if (f.existsSync()) f.deleteSync();
    return tmp.renameSync(dest);
  }

  /// First 64-hex word of the .sha256 file; null if it cannot be fetched (the check is then skipped, not failed).
  Future<String?> _expectedHash(String url) async {
    try {
      final r = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return null;
      final m = RegExp(r'[0-9a-fA-F]{64}').firstMatch(r.body);
      return m?.group(0)?.toLowerCase();
    } catch (_) {
      return null;
    }
  }

  void close() => _client.close();
}

/// Dart's version string ends with the target, e.g. `"android_arm64"` or `"windows_x64"`.
String currentAbi() {
  final v = Platform.version;
  if (v.contains('android_arm64')) return 'arm64-v8a';
  if (v.contains('android_arm')) return 'armeabi-v7a';
  if (v.contains('android_x64')) return 'x86_64';
  return '';
}

UpdateInfo? parseRelease(Map<String, dynamic> json, String current, {required String platform, String abi = ''}) {
  final tag = (json['tag_name'] as String? ?? '');
  if (json['draft'] == true || json['prerelease'] == true) return null;
  if (compareVersions(tag, current) <= 0) return null;
  final assets = (json['assets'] as List? ?? []).cast<Map<String, dynamic>>();
  final a = pickAsset(assets, platform, abi);
  if (a == null) return null;
  return UpdateInfo(
    version: tag.replaceFirst(RegExp(r'^[vV]'), ''),
    notes: (json['body'] as String? ?? '').trim(),
    assetName: a['name'] as String,
    assetUrl: a['browser_download_url'] as String,
    pageUrl: json['html_url'] as String? ?? '',
    size: (a['size'] as num?)?.toInt() ?? 0,
    sha256Url: assets.cast<Map<String, dynamic>>().where((x) => x['name'] == '${a['name']}.sha256').map((x) => x['browser_download_url'] as String).firstOrNull ?? '',
  );
}

Map<String, dynamic>? pickAsset(List<Map<String, dynamic>> assets, String platform, String abi) {
  bool has(Map<String, dynamic> a, bool Function(String) f) => f((a['name'] as String? ?? '').toLowerCase());
  if (platform == 'android') {
    final apks = assets.where((a) => has(a, (n) => n.endsWith('.apk'))).toList();
    final wanted = apks.where((a) => abi.isNotEmpty && has(a, (n) => n.contains(abi.toLowerCase()))).toList();
    if (wanted.isNotEmpty) return wanted.first;
    // unknown ABI: arm64 covers almost every phone made since 2017
    final arm64 = apks.where((a) => has(a, (n) => n.contains('arm64'))).toList();
    return arm64.isNotEmpty ? arm64.first : (apks.isEmpty ? null : apks.first);
  }
  final setups = assets.where((a) => has(a, (n) => n.contains('setup') && n.endsWith('.exe'))).toList();
  // The installer only overwrites files and keeps the models already on disk, so the small Lite build is the best update
  final lite = setups.where((a) => has(a, (n) => n.contains('lite'))).toList();
  if (lite.isNotEmpty) return lite.first;
  return setups.isEmpty ? null : setups.first;
}

/// Compares "v1.4.0", "1.4.0+3" style versions numerically. >0 when [a] is newer.
int compareVersions(String a, String b) {
  List<int> parts(String v) =>
      v.replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first.split('.').map((e) => int.tryParse(e) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}
