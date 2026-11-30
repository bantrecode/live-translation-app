import 'dart:convert';
import 'dart:io';

/// A local stand-in for the GitHub Releases API plus asset downloads, used to test updating
/// without publishing a real release. [latestTag] null = no release published (404).
class FakeGithub {
  FakeGithub({this.latestTag, this.assetBytes = const [], this.status = 200, this.truncate = false});
  String? latestTag;
  List<int> assetBytes;
  int status; // forced status for the API call
  String? sha256Text; // content of the published .sha256 file; null = none published
  bool truncate; // send fewer bytes than announced, to simulate a cut connection
  late HttpServer _server;
  var apiHits = 0;

  String get base => 'http://127.0.0.1:${_server.port}';

  Future<FakeGithub> start() async {
    _server = await HttpServer.bind('127.0.0.1', 0);
    _server.listen((req) async {
      final res = req.response;
      if (req.uri.path.endsWith('/releases/latest')) {
        apiHits++;
        if (status != 200 || latestTag == null) {
          res.statusCode = status != 200 ? status : 404;
        } else {
          final v = latestTag!.replaceFirst('v', '');
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode({
            'tag_name': latestTag,
            'html_url': '$base/release',
            'body': 'Ghi chú bản $v',
            'draft': false,
            'prerelease': false,
            'assets': [
              for (final n in [
                'LiveTranslation_Setup_v$v.exe',
                'LiveTranslation_v${v}_Portable.zip',
                'LiveTranslation_v${v}_arm64-v8a.apk',
                'LiveTranslation_v${v}_armeabi-v7a.apk',
                if (sha256Text != null) 'LiveTranslation_Setup_v$v.exe.sha256',
              ])
                {'name': n, 'size': assetBytes.length, 'browser_download_url': '$base/dl/$n'}
            ],
          }));
        }
      } else if (req.uri.path.endsWith('.sha256')) {
        res.write(sha256Text ?? '');
      } else if (req.uri.path.startsWith('/dl/')) {
        res.contentLength = assetBytes.length;
        if (truncate) {
          // announce the full size, send half, then drop the connection
          final socket = await res.detachSocket(writeHeaders: true);
          socket.add(assetBytes.sublist(0, assetBytes.length ~/ 2));
          await socket.flush();
          socket.destroy();
          return;
        }
        res.add(assetBytes);
      } else {
        res.statusCode = 404;
      }
      await res.close();
    });
    return this;
  }

  Future<void> stop() => _server.close(force: true);
}
