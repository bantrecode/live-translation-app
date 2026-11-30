import 'dart:convert';
import 'dart:io';

/// What this device actually has, read from the operating system. Fields that cannot be read stay
/// null/empty so the UI can say "không đọc được" instead of guessing.
class HardwareInfo {
  const HardwareInfo({
    this.totalRamGb,
    this.freeRamGb,
    this.cpuName = '',
    this.cores = 0,
    this.gpus = const [],
    this.freeDiskGb,
    this.os = '',
  });
  final double? totalRamGb;
  final double? freeRamGb;
  final String cpuName;
  final int cores;
  final List<String> gpus;
  final double? freeDiskGb; // on the drive that holds the models
  final String os;

  bool get hasNvidia => gpus.any((g) => g.toLowerCase().contains('nvidia'));

  /// Reads the current machine. Never throws.
  static Future<HardwareInfo> detect({String? modelDir}) async {
    try {
      if (Platform.isWindows) return await _windows(modelDir);
      if (Platform.isAndroid || Platform.isLinux) return await _procfs();
    } catch (_) {}
    return HardwareInfo(cores: Platform.numberOfProcessors, os: Platform.operatingSystem);
  }

  static Future<HardwareInfo> _windows(String? modelDir) async {
    final drive = (modelDir != null && modelDir.length > 1 && modelDir[1] == ':') ? modelDir[0] : 'C';
    final script = '''
\$os = Get-CimInstance Win32_OperatingSystem
\$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
\$gpu = @(Get-CimInstance Win32_VideoController | ForEach-Object { \$_.Name })
\$disk = Get-PSDrive -Name '$drive' -ErrorAction SilentlyContinue
[pscustomobject]@{
  totalKb = \$os.TotalVisibleMemorySize; freeKb = \$os.FreePhysicalMemory
  cpu = \$cpu.Name; cores = \$cpu.NumberOfLogicalProcessors; gpus = \$gpu
  diskFree = if (\$disk) { \$disk.Free } else { \$null }; os = \$os.Caption
} | ConvertTo-Json -Compress
''';
    final r = await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', script]).timeout(const Duration(seconds: 12));
    if (r.exitCode != 0) throw Exception(r.stderr);
    return parseWindows(jsonDecode((r.stdout as String).trim()) as Map<String, dynamic>);
  }

  /// Turns the PowerShell JSON into a [HardwareInfo]. Public so it can be tested with captured output.
  static HardwareInfo parseWindows(Map<String, dynamic> j) {
    double? gb(num? kb) => kb == null ? null : kb / 1024 / 1024;
    final g = j['gpus'];
    return HardwareInfo(
      totalRamGb: gb(j['totalKb'] as num?),
      freeRamGb: gb(j['freeKb'] as num?),
      cpuName: ((j['cpu'] as String?) ?? '').trim(),
      cores: (j['cores'] as num?)?.toInt() ?? Platform.numberOfProcessors,
      gpus: g is List ? g.map((e) => '$e').toList() : (g is String ? [g] : const []),
      freeDiskGb: j['diskFree'] == null ? null : (j['diskFree'] as num) / 1024 / 1024 / 1024,
      os: ((j['os'] as String?) ?? '').trim(),
    );
  }

  static Future<HardwareInfo> _procfs() async {
    final mem = parseMeminfo(await File('/proc/meminfo').readAsString());
    return HardwareInfo(
      totalRamGb: mem.$1,
      freeRamGb: mem.$2,
      cores: Platform.numberOfProcessors,
      os: Platform.isAndroid ? 'Android' : 'Linux',
    );
  }

  /// (total GB, available GB) from /proc/meminfo text.
  static (double?, double?) parseMeminfo(String text) {
    double? kb(String key) {
      final m = RegExp('^$key:\\s+(\\d+)', multiLine: true).firstMatch(text);
      return m == null ? null : int.parse(m.group(1)!) / 1024 / 1024;
    }

    return (kb('MemTotal'), kb('MemAvailable'));
  }
}

/// What to run on a machine like this one.
class Recommendation {
  const Recommendation({required this.tier, required this.whisper, required this.llm, required this.notes, required this.canRunLocalLlm});
  final String tier; // e.g. "Máy cấu hình thấp"
  final String whisper; // model id from the settings lists
  final String llm; // human readable
  final bool canRunLocalLlm;
  final List<String> notes;
}

/// Picks models from the measured RAM / GPU / disk. Thresholds follow the measured model footprints
/// (Whisper small ~0,65 GB, envit5 ~0,4 GB, Qwen 3B ~2,4 GB, app ~0,15 GB, plus headroom for Windows and Zoom).
Recommendation recommend(HardwareInfo h, {required bool mobile}) {
  final ram = h.totalRamGb;
  final notes = <String>[];
  if (ram == null) {
    return const Recommendation(
        tier: 'Không đọc được cấu hình',
        whisper: '',
        llm: '',
        canRunLocalLlm: false,
        notes: ['Không đọc được RAM của máy nên chưa thể đề xuất. Dùng mặc định của app.']);
  }
  if (h.freeDiskGb != null && h.freeDiskGb! < 5) {
    notes.add('Ổ đĩa chứa mô hình chỉ còn ${h.freeDiskGb!.toStringAsFixed(1)} GB trống, chưa đủ để tải thêm mô hình lớn.');
  }
  if (h.freeRamGb != null && h.freeRamGb! < 1.5) {
    notes.add('RAM đang trống chỉ ${h.freeRamGb!.toStringAsFixed(1)} GB: hãy đóng bớt ứng dụng trước khi dịch.');
  }
  if (mobile) {
    if (ram < 4) {
      return Recommendation(tier: 'Điện thoại cấu hình thấp', whisper: 'tiny', llm: 'Không chạy AI trên máy, dùng Gemini/Claude khi cần tóm tắt', canRunLocalLlm: false, notes: notes);
    }
    if (ram < 8) {
      return Recommendation(tier: 'Điện thoại tầm trung', whisper: 'base', llm: 'Dùng Gemini/Claude để tóm tắt', canRunLocalLlm: false, notes: notes);
    }
    return Recommendation(tier: 'Điện thoại cao cấp', whisper: 'small', llm: 'Dùng Gemini/Claude để tóm tắt', canRunLocalLlm: false, notes: notes);
  }
  if (ram < 6) {
    notes.add('Dưới 6 GB RAM: nên dùng Gemini/Claude để tóm tắt thay vì chạy AI trên máy.');
    return Recommendation(tier: 'Máy cấu hình thấp', whisper: 'base.en', llm: 'Không nên chạy LLM trên máy', canRunLocalLlm: false, notes: notes);
  }
  if (ram < 12) {
    return Recommendation(tier: 'Máy phổ thông (8 GB)', whisper: 'base.en', llm: 'Qwen2.5-1.5B hoặc 3B (Q4_K_M)', canRunLocalLlm: true, notes: [
      ...notes,
      'Chạy đồng thời khoảng 2,5 GB RAM, còn dư cho Zoom và trình duyệt.',
    ]);
  }
  if (ram < 24) {
    return Recommendation(tier: 'Máy khá (16 GB)', whisper: 'small.en', llm: h.hasNvidia ? 'Qwen2.5-7B qua Ollama (tận dụng GPU NVIDIA)' : 'Qwen2.5-3B, hoặc 7B qua Ollama nếu chịu chậm', canRunLocalLlm: true, notes: notes);
  }
  return Recommendation(
      tier: h.hasNvidia ? 'Máy mạnh có GPU NVIDIA' : 'Máy mạnh (24 GB trở lên)',
      whisper: 'distil-large-v3.5',
      llm: h.hasNvidia ? 'Qwen2.5-7B hoặc 14B qua Ollama chạy GPU' : 'Qwen2.5-7B qua Ollama (CPU, chậm hơn GPU)',
      canRunLocalLlm: true,
      notes: notes);
}
