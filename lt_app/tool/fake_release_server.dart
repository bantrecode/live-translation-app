// Fake GitHub Releases server for trying the "Cập nhật ứng dụng" button without publishing anything.
//
//   dart run tool/fake_release_server.dart [--tag v9.9.9] [--asset path/to/Setup.exe] [--port 8787]
//
// Then start the app pointing at it:
//   PowerShell:  $env:LT_UPDATE_API = 'http://127.0.0.1:8787'; flutter run -d windows
//
// With --asset the file is served as the installer (e.g. dist/LiveTranslation_Setup_v1.4.0.exe), so the
// whole path "check → download → run installer → app closes" can be exercised for real.
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  String opt(String name, String fallback) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : fallback;
  }

  final tag = opt('--tag', 'v9.9.9');
  final port = int.parse(opt('--port', '8787'));
  final assetPath = opt('--asset', '');
  final bytes = assetPath.isEmpty ? List<int>.generate(3 * 1024 * 1024, (i) => i % 256) : File(assetPath).readAsBytesSync();
  final v = tag.replaceFirst('v', '');

  final server = await HttpServer.bind('127.0.0.1', port);
  final base = 'http://127.0.0.1:$port';
  stdout.writeln('Fake GitHub on $base serving $tag (${bytes.length} bytes). Ctrl+C to stop.');
  await for (final req in server) {
    final res = req.response;
    stdout.writeln('${req.method} ${req.uri.path}');
    if (req.uri.path.endsWith('/releases/latest')) {
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode({
        'tag_name': tag,
        'html_url': '$base/release',
        'body': 'Bản thử nghiệm $v:\n- Nút cập nhật trong app\n- Sửa lỗi nhỏ',
        'assets': [
          for (final n in ['LiveTranslation_Setup_v$v.exe', 'LiveTranslation_v${v}_arm64-v8a.apk', 'LiveTranslation_v${v}_armeabi-v7a.apk'])
            {'name': n, 'size': bytes.length, 'browser_download_url': '$base/dl/$n'}
        ],
      }));
    } else if (req.uri.path.startsWith('/dl/')) {
      res.contentLength = bytes.length;
      // dribble the file out so the progress bar is visible
      const chunk = 256 * 1024;
      for (var i = 0; i < bytes.length; i += chunk) {
        res.add(bytes.sublist(i, i + chunk > bytes.length ? bytes.length : i + chunk));
        await res.flush();
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    } else {
      res.statusCode = 404;
    }
    await res.close();
  }
}
