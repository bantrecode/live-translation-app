import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../system/kill_on_exit.dart';
import '../data/services.dart';

/// Offline components, found under any of the model roots (first the folder shipped next to the exe,
/// then the per-user download folder):
///   translator/lt_translator.exe + envit5/  -> EN<->VI translation (VietAI envit5, CTranslate2 int8)
///   llama/llama-server.exe + llm/*.gguf      -> small local LLM for summaries / refinement
String? _firstExisting(List<String> roots, String relative) {
  for (final r in roots) {
    final p = '$r/$relative';
    if (File(p).existsSync()) return p;
  }
  return null;
}

/// Offline EN<->VI translator: a bundled sidecar process speaking JSON lines over stdin/stdout.
class LocalTranslator {
  LocalTranslator(this.roots, {this.startTimeout = const Duration(seconds: 180)});
  final List<String> roots;

  /// Loading the 270 MB model can take a long time on a slow disk or while antivirus scans the files.
  Duration startTimeout;

  Process? _proc;
  Future<void>? _starting;
  final _pending = <int, Completer<String>>{};
  var _nextId = 0;

  String? get _exe => _firstExisting(roots, 'translator/lt_translator.exe');
  String? get _modelDir {
    final f = _firstExisting(roots, 'envit5/model.bin');
    return f == null ? null : File(f).parent.path;
  }

  bool get available => _exe != null && _modelDir != null;

  /// Starts loading the model in the background so the first sentence does not wait for it.
  void warmUp() {
    if (!available) return;
    (_starting ??= _start()).then((_) {}, onError: (Object _) {});
  }

  Future<void> _start() async {
    Process? started;
    try {
      await _launch((p) => started = p);
    } catch (_) {
      // a failed start must not poison later calls: forget it so the next sentence tries again
      started?.kill();
      if (identical(_proc, started)) _proc = null;
      _starting = null;
      rethrow;
    }
  }

  Future<void> _launch(void Function(Process) onProcess) async {
    final proc = await Process.start(_exe!, ['--model', _modelDir!]);
    onProcess(proc);
    KillOnExit.add(proc.pid); // never outlive the app
    _proc = proc;
    final ready = Completer<void>();
    proc.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      try {
        final m = jsonDecode(line) as Map<String, dynamic>;
        if (m['ready'] == true) {
          if (!ready.isCompleted) ready.complete();
          return;
        }
        final c = _pending.remove(m['id'] as int?);
        if (c == null) return;
        if (m['error'] != null) {
          c.completeError(Exception(m['error']));
        } else {
          c.complete(m['text'] as String? ?? '');
        }
      } catch (_) {}
    }, onDone: () {
      if (!identical(_proc, proc)) {
        if (!ready.isCompleted) ready.completeError(Exception('Bộ dịch offline không khởi động được'));
        return; // an abandoned attempt: do not disturb the one that replaced it
      }
      _proc = null;
      _starting = null;
      for (final c in _pending.values) {
        c.completeError(Exception('Bộ dịch offline đã dừng'));
      }
      _pending.clear();
      if (!ready.isCompleted) ready.completeError(Exception('Bộ dịch offline không khởi động được'));
    });
    proc.stderr.drain<void>(); // an unread pipe would eventually block the child
    await ready.future.timeout(startTimeout);
  }

  Future<String> translate(String text, String from, String to) async {
    if (!available) throw Exception('Chưa có bộ dịch offline (envit5)');
    await (_starting ??= _start());
    final id = _nextId++;
    final c = Completer<String>();
    _pending[id] = c;
    _proc!.stdin.writeln(jsonEncode({'id': id, 'dir': from == 'en' ? 'en2vi' : 'vi2en', 'text': text}));
    return c.future.timeout(const Duration(seconds: 30), onTimeout: () {
      _pending.remove(id);
      throw TimeoutException('Bộ dịch offline phản hồi quá lâu');
    });
  }

  void dispose() {
    _proc?.kill();
    _proc = null;
    _starting = null;
    for (final c in _pending.values) {
      c.completeError(Exception('Bộ dịch offline đã dừng'));
    }
    _pending.clear();
  }
}

/// Offline LLM: supports both bundled llama.cpp (llama-server.exe + GGUF) and external
/// OpenAI-compatible local endpoints like Ollama (http://127.0.0.1:11434/v1) or LM Studio.
class LocalLlm {
  LocalLlm(this.roots, {this.settings});
  final List<String> roots;
  final Settings? settings;

  Process? _proc;
  int? _port;
  Future<void>? _starting;

  String? get _exe => _firstExisting(roots, 'llama/llama-server.exe');
  String? get _model {
    for (final r in roots) {
      final dir = Directory('$r/llm');
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync()) {
        if (f is File && f.path.endsWith('.gguf')) return f.path;
      }
    }
    return null;
  }

  bool get isCustom => settings?.localAiProvider == 'custom';

  bool get available {
    if (isCustom) {
      return (settings?.customLlmEndpoint.trim().isNotEmpty ?? false);
    }
    return _exe != null && _model != null;
  }

  /// Short model name for display, e.g. "qwen2.5-3b-instruct-q4_k_m" or "Ollama (qwen2.5:7b)".
  String get modelName {
    if (isCustom) {
      final m = settings?.customLlmModel.trim() ?? 'default';
      return 'Ollama/LM Studio ($m)';
    }
    final m = _model;
    if (m == null) return '';
    final name = m.replaceAll('\\', '/').split('/').last;
    return name.endsWith('.gguf') ? name.substring(0, name.length - 5) : name;
  }

  /// Tests an external OpenAI-compatible local endpoint (e.g. Ollama, LM Studio).
  static Future<String> testEndpoint(String endpoint, String model, {String apiKey = ''}) async {
    final cleanEndpoint = endpoint.trim().replaceAll(RegExp(r'/+$'), '');
    final url = cleanEndpoint.endsWith('/chat/completions') ? cleanEndpoint : '$cleanEndpoint/chat/completions';
    final headers = {
      'content-type': 'application/json',
      if (apiKey.trim().isNotEmpty) 'authorization': 'Bearer ${apiKey.trim()}',
    };
    final sw = Stopwatch()..start();
    final res = await http.post(
      Uri.parse(url),
      headers: headers,
      body: jsonEncode({
        'model': model.trim().isEmpty ? 'default' : model.trim(),
        'messages': [
          {'role': 'user', 'content': 'Chào bạn, trả lời 1 từ: OK.'},
        ],
        'max_tokens': 15,
        'temperature': 0.1,
      }),
    ).timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception('Lỗi HTTP ${res.statusCode}: ${res.body}');
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final choices = data['choices'] as List;
    if (choices.isEmpty) throw Exception('Máy chủ không trả về kết quả');
    final reply = (choices[0]['message']['content'] as String).trim();
    return 'Kết nối thành công (${sw.elapsedMilliseconds}ms): $reply';
  }

  Future<void> _start() async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();
    final threads = (Platform.numberOfProcessors * 3 ~/ 4).clamp(2, 12);
    final proc = await Process.start(_exe!, [
      '-m', _model!,
      '--host', '127.0.0.1',
      '--port', '$port',
      '-c', '8192',
      '-t', '$threads',
      '--no-webui',
    ]);
    KillOnExit.add(proc.pid); // never outlive the app
    _proc = proc;
    _port = port;
    proc.stdout.drain<void>();
    proc.stderr.drain<void>();
    unawaited(proc.exitCode.then((_) {
      _proc = null;
      _starting = null;
    }));
    // wait until the model is loaded
    final deadline = DateTime.now().add(const Duration(minutes: 3));
    while (DateTime.now().isBefore(deadline)) {
      if (_proc == null) throw Exception('AI trên máy không khởi động được');
      try {
        final r = await http.get(Uri.parse('http://127.0.0.1:$port/health')).timeout(const Duration(seconds: 2));
        if (r.statusCode == 200) return;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    throw TimeoutException('AI trên máy nạp mô hình quá lâu');
  }

  Future<String> generate(String prompt, {String? system, bool json = false, int maxTokens = 1500}) async {
    if (!available) throw Exception('Chưa có AI chạy trên máy (llama.cpp + mô hình GGUF hoặc Ollama)');

    if (isCustom) {
      final endpoint = settings!.customLlmEndpoint.trim().replaceAll(RegExp(r'/+$'), '');
      final url = endpoint.endsWith('/chat/completions') ? endpoint : '$endpoint/chat/completions';
      final model = settings!.customLlmModel.trim().isEmpty ? 'default' : settings!.customLlmModel.trim();
      final headers = {
        'content-type': 'application/json',
        if (settings!.customLlmApiKey.trim().isNotEmpty) 'authorization': 'Bearer ${settings!.customLlmApiKey.trim()}',
      };

      final res = await http.post(
        Uri.parse(url),
        headers: headers,
        body: jsonEncode({
          'model': model,
          'messages': [
            if (system != null) {'role': 'system', 'content': system},
            {'role': 'user', 'content': prompt},
          ],
          'temperature': 0.2,
          'max_tokens': maxTokens,
          if (json) 'response_format': {'type': 'json_object'},
        }),
      ).timeout(const Duration(minutes: 5));

      if (res.statusCode != 200) {
        throw Exception('Custom Local AI ($model) lỗi ${res.statusCode}: ${res.body}');
      }
      final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final choices = data['choices'] as List;
      if (choices.isEmpty) throw Exception('Custom Local AI không trả lời');
      return (choices[0]['message']['content'] as String).trim();
    }

    // Built-in llama-server
    await (_starting ??= _start());
    final res = await http
        .post(
          Uri.parse('http://127.0.0.1:$_port/v1/chat/completions'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'messages': [
              if (system != null) {'role': 'system', 'content': system},
              {'role': 'user', 'content': prompt},
            ],
            'temperature': 0.2,
            'max_tokens': maxTokens,
            if (json) 'response_format': {'type': 'json_object'},
          }),
        )
        .timeout(const Duration(minutes: 10));
    if (res.statusCode != 200) throw Exception('AI trên máy lỗi ${res.statusCode}: ${res.body}');
    return (jsonDecode(utf8.decode(res.bodyBytes))['choices'][0]['message']['content'] as String).trim();
  }

  void dispose() {
    _proc?.kill();
    _proc = null;
    _starting = null;
  }
}

/// The offline toolkit shared by the whole app.
class LocalAi {
  LocalAi(List<String> roots, {Settings? settings, Duration translatorStartTimeout = const Duration(seconds: 180)})
      : translator = LocalTranslator(roots, startTimeout: translatorStartTimeout),
        llm = LocalLlm(roots, settings: settings);
  final LocalTranslator translator;
  final LocalLlm llm;

  void dispose() {
    translator.dispose();
    llm.dispose();
  }
}
