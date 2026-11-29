// ignore_for_file: avoid_print
// Dev check: the same probe the app uses to decide online/offline.
import 'package:http/http.dart' as http;

Future<void> main() async {
  final sw = Stopwatch()..start();
  try {
    final r = await http.get(Uri.parse('https://www.gstatic.com/generate_204')).timeout(const Duration(seconds: 4));
    print('status ${r.statusCode} in ${sw.elapsedMilliseconds} ms');
  } catch (e) {
    print('FAILED after ${sw.elapsedMilliseconds} ms: $e');
  }
}
