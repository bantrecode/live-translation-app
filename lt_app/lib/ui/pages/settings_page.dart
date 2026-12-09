import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:flutter/material.dart';

import '../../core/system/path_helper.dart';
import '../../core/stt/model_manager.dart';

import '../../core/audio/audio_capture.dart';
import '../../core/engine/engine.dart';
import '../../core/ai/gemini.dart';
import '../../core/ai/local_ai.dart';
import '../../core/audio/segmenter.dart' show levelMeter;
import '../../core/data/services.dart';
import '../theme/subtitle_style.dart';
import '../widgets/update_card.dart';
import '../../core/system/hardware.dart';

const _englishModels = [
  ('base.en', 'Nhanh', 'Tiếng Anh rõ, máy yếu · tải ~210 MB'),
  ('small.en', 'Cân bằng', 'Đa số trường hợp · tải ~640 MB'),
  ('distil-large-v3.5', 'Chính xác nhất (khuyên dùng)', 'Giọng Ấn Độ / khó nghe. Đo trên máy phát triển: ~2,4 giây/câu so với ~1,7 giây của small.en · tải ~530 MB'),
];

const _multilingualModels = [
  ('small', 'Chính xác cao (Khuyên dùng cho Tiếng Việt)', 'Tải ~460 MB · Nhận diện chuẩn dấu tiếng Việt, đúng ngữ pháp và từ vựng, ít lỗi nhất'),
  ('base', 'Nhanh & Nhẹ', 'Tải ~140 MB · Nhận diện tiếng Anh tốt, tiếng Việt ở mức cơ bản, tiết kiệm pin'),
  ('tiny', 'Siêu nhẹ', 'Tải ~75 MB · Rất nhẹ, tải nhanh nhưng tiếng Việt độ chính xác thấp'),
];

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.settings, required this.engine});
  final Settings settings;
  final Engine engine;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final _gemini = TextEditingController(text: widget.settings.geminiKey);
  late final _glossary = TextEditingController(text: widget.settings.glossary);
  // fetched when the page opens (if a key exists) and again on demand, never per keystroke
  late Future<List<String>>? _geminiModels = widget.settings.geminiKey.isEmpty ? null : GeminiModels.ranked(widget.settings.geminiKey);
  late final _claude = TextEditingController(text: widget.settings.anthropicKey);
  late var _model = widget.settings.englishModel;
  late var _viModel = widget.settings.vietnameseModel;
  late var _rms = widget.settings.speechRms;
  late var _micRms = widget.settings.micRms;
  late var _headphones = widget.settings.headphones;
  late var _fastResponse = widget.settings.fastResponse;
  late var _stitchSentences = widget.settings.stitchSentences;
  late final _customEndpoint = TextEditingController(text: widget.settings.customLlmEndpoint);
  late final _customModel = TextEditingController(text: widget.settings.customLlmModel);
  late var _localAiProvider = widget.settings.localAiProvider;
  String? _testStatus;
  bool _testingCustomLlm = false;

  Settings get s => widget.settings;

  // measured once when the page opens; the model folder tells us which disk to report
  late final Future<(HardwareInfo, Recommendation)> _hardware = () async {
    final h = await HardwareInfo.detect(modelDir: await primaryModelDir().catchError((_) => ''));
    return (h, recommend(h, mobile: !Platform.isWindows));
  }();

  late var _devices = _loadDevices();

  // microphone check: loudest level heard per device id, while the user says a few words
  Map<String, double>? _micResults;
  var _micTesting = false;
  String? _dlStatus;
  double? _dlProgress;
  var _downloadingTranslator = false;

  @override
  void dispose() {
    _gemini.dispose();
    _glossary.dispose();
    _claude.dispose();
    _customEndpoint.dispose();
    _customModel.dispose();
    super.dispose();
  }

  Future<void> _testCustomLlm() async {
    setState(() {
      _testingCustomLlm = true;
      _testStatus = 'Đang kiểm tra kết nối...';
    });
    try {
      final res = await LocalLlm.testEndpoint(_customEndpoint.text, _customModel.text);
      if (mounted) setState(() => _testStatus = res);
    } catch (e) {
      if (mounted) setState(() => _testStatus = 'Lỗi kết nối: $e');
    } finally {
      if (mounted) setState(() => _testingCustomLlm = false);
    }
  }

  Future<(List<({String id, String name})>, List<({String id, String name})>)> _loadDevices() async {
    final mics = await AudioCapture.microphones().catchError((_) => <({String id, String name})>[]);
    final speakers = await AudioCapture.speakers().catchError((_) => <({String id, String name})>[]);
    return (mics, speakers);
  }

  Widget _deviceDropdown(String label, List<({String id, String name})> items, String current, String key) {
    final value = items.any((d) => d.id == current) ? current : '';
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        const DropdownMenuItem(value: '', child: Text('Mặc định của Windows')),
        for (final d in items) DropdownMenuItem(value: d.id, child: Text(d.name, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (v) => s.set(key, v ?? ''),
    );
  }

  /// Listens to every microphone for 3 s each so the user can see which one actually hears them.
  Future<void> _runMicCheck(List<({String id, String name})> mics) async {
    setState(() {
      _micTesting = true;
      _micResults = {};
    });
    for (final m in mics) {
      final level = await AudioCapture.measureMic(m.id, const Duration(seconds: 3)).catchError((_) => -1.0);
      if (!mounted) return;
      setState(() => _micResults![m.id] = level);
    }
    if (mounted) setState(() => _micTesting = false);
  }

  Widget _micCheck(List<({String id, String name})> mics) {
    ({String text, Color color}) verdict(double level) {
      if (level < 0) return (text: 'Lỗi mở micro', color: Colors.red);
      if (level < 30) return (text: 'Gần như không có tiếng (kiểm tra nút mute/âm lượng)', color: Colors.orange);
      if (level < 150) return (text: 'Tín hiệu yếu (nói gần hơn hoặc tăng volume)', color: Colors.amber);
      return (text: 'Tốt, nghe rõ', color: Colors.green);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      OutlinedButton.icon(
        icon: _micTesting
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.mic),
        label: Text(_micTesting ? 'Đang nghe từng micro (hãy nói gì đó)...' : 'Kiểm tra micro'),
        onPressed: _micTesting || mics.isEmpty ? null : () => _runMicCheck(mics),
      ),
      if (_micResults != null)
        for (final m in mics)
          if (_micResults!.containsKey(m.id))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                SizedBox(width: 220, child: Text(m.name, overflow: TextOverflow.ellipsis)),
                SizedBox(
                  width: 120,
                  child: LinearProgressIndicator(value: levelMeter(_micResults![m.id]!), color: verdict(_micResults![m.id]!).color),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(verdict(_micResults![m.id]!).text, style: TextStyle(color: verdict(_micResults![m.id]!).color, fontSize: 12))),
                TextButton(
                  onPressed: () {
                    s.set('micDevice', m.id);
                    setState(() {});
                  },
                  child: Text(s.micDevice == m.id ? 'Đang dùng' : 'Dùng micro này'),
                ),
              ]),
            ),
    ]);
  }

  Widget _deviceSection() => _section(
        'Thiết bị âm thanh',
        'Mặc định app dùng micro và loa mặc định của Windows. Chọn thiết bị khác nếu bạn nghe bằng tai nghe Bluetooth/HDMI hoặc có nhiều micro. Áp dụng ở lần bấm Bắt đầu kế tiếp.',
        [
          FutureBuilder(
            future: _devices,
            builder: (context, snap) {
              if (!snap.hasData) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
              final (mics, speakers) = snap.data!;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _deviceDropdown('Loa / tai nghe cần nghe (âm thanh Zoom)', speakers, s.speakerDevice, 'speakerDevice'),
                const SizedBox(height: 12),
                _deviceDropdown('Micro của bạn (chế độ Họp)', mics, s.micDevice, 'micDevice'),
                const SizedBox(height: 12),
                DropdownButtonFormField<double>(
                  initialValue: s.micGain,
                  decoration: const InputDecoration(
                    labelText: 'Khuếch đại tín hiệu micro (Software Gain Boost)',
                    helperText: 'Tăng âm lượng micro số nếu giọng nói bị nhỏ hoặc ngồi xa laptop (mặc định 2.0x).',
                  ),
                  items: const [
                    DropdownMenuItem(value: 1.0, child: Text('1.0x (Mặc định không tăng)')),
                    DropdownMenuItem(value: 1.5, child: Text('1.5x (Tăng nhẹ)')),
                    DropdownMenuItem(value: 2.0, child: Text('2.0x (Khuyên dùng cho laptop)')),
                    DropdownMenuItem(value: 2.5, child: Text('2.5x (Tăng cao)')),
                    DropdownMenuItem(value: 3.0, child: Text('3.0x (Tối đa - ngồi xa máy)')),
                  ],
                  onChanged: (v) {
                    if (v != null) s.micGain = v;
                  },
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, size: 20, color: Colors.blueAccent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Mẹo tăng mic Windows: Chuột phải biểu tượng Loa góc phải Taskbar → Sound settings → Input → Chọn Micro → Kéo Volume lên 90–100%.',
                          style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _micCheck(mics),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: const Text('Quét lại thiết bị'),
                    onPressed: () => setState(() => _devices = _loadDevices()),
                  ),
                ),
              ]);
            },
          ),
        ],
      );

  Widget _section(String title, String? hint, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              if (hint != null) ...[
                const SizedBox(height: 6),
                Text(hint, style: TextStyle(color: Theme.of(context).colorScheme.outline, fontSize: 13)),
              ],
              const SizedBox(height: 12),
              ...children,
            ]),
          ),
        ),
      );

  Widget _status(bool ok, String label, String detail) => ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(ok ? Icons.check_circle : Icons.error_outline, color: ok ? Colors.green : Colors.orange),
        title: Text(label),
        subtitle: Text(detail),
      );

  /// Offline toolkit: what is installed, custom Ollama/LM Studio endpoints, and RAM analysis.
  Widget _offlineSection(BuildContext context) {
    final ai = widget.engine.localAi;
    final cs = Theme.of(context).colorScheme;
    return _section(
        'AI chạy trên máy (offline)',
        'Mặc định ưu tiên trực tuyến cho chính xác (Google dịch, Gemini). Khi mất mạng hoặc Gemini hết lượt, app tự chuyển sang các mô hình dưới đây.',
        [
          ValueListenableBuilder<bool>(
            valueListenable: widget.engine.network.online,
            builder: (_, online, _) => _status(online, 'Kết nối mạng của thiết bị',
                online ? 'Có mạng: dùng Google dịch và Gemini (nhận biết tự động, kiểm tra định kỳ)' : 'Không có mạng: tự chuyển sang mô hình trên máy, có mạng lại sẽ tự quay về trực tuyến'),
          ),
          _status(ai.translator.available, 'Bộ dịch Anh ⇄ Việt (VietAI envit5)',
              ai.translator.available ? 'Sẵn sàng · ~0,2 giây/câu' : 'Chưa cài. Bấm "Tải bộ dịch offline" bên dưới (cần mạng, chỉ một lần).'),
          _status(ai.llm.available, 'AI tóm tắt / tinh chỉnh',
              ai.llm.available ? 'Sẵn sàng · ${ai.llm.modelName}' : 'Chưa cấu hình hoặc chưa có mô hình khả dụng.'),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.folder_zip_outlined, size: 20, color: cs.primary),
                      const SizedBox(width: 8),
                      const Text(
                        'Quản lý mô hình Offline',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    ai.translator.available && ai.llm.available
                        ? 'Đã tìm thấy mô hình trên máy. Bạn có thể mở thư mục models để quản lý hoặc thêm mô hình.'
                        : 'Mô hình offline giúp dịch và tóm tắt khi mất mạng. Bạn có thể mở thư mục models hoặc xem link tải trực tiếp:',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  if (Platform.isWindows && !ai.translator.available) ...[
                    FilledButton.icon(
                      icon: const Icon(Icons.download, size: 16),
                      label: Text(_downloadingTranslator ? 'Đang tải...' : 'Tải bộ dịch offline (một lần, ~250 MB)'),
                      onPressed: _downloadingTranslator ? null : _downloadTranslator,
                    ),
                    if (_downloadingTranslator || _dlStatus != null) ...[
                      const SizedBox(height: 6),
                      if (_downloadingTranslator) LinearProgressIndicator(value: _dlProgress),
                      if (_dlStatus != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_dlStatus!, style: const TextStyle(fontSize: 12))),
                    ],
                    const SizedBox(height: 10),
                  ],
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.folder_open, size: 16),
                        label: const Text('Mở thư mục models'),
                        onPressed: _openModelsFolder,
                      ),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.cloud_download_outlined, size: 16),
                        label: const Text('Tải mô hình offline'),
                        onPressed: () => _showModelLinksDialog(context),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.sync, size: 16),
                        label: const Text('Quét lại mô hình'),
                        onPressed: _rescanModels,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Chế độ offline'),
            subtitle: const Text('Chỉ dùng mô hình trên máy. Không gửi văn bản tới Google hay Gemini. Kém chính xác hơn chế độ trực tuyến.'),
            value: s.offlineMode,
            onChanged: (v) => s.set('offlineMode', v),
          ),
          if (Platform.isAndroid)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Nhận diện giọng nói trực tuyến (Gemini)'),
              subtitle: Text(s.geminiKey.isEmpty
                  ? 'Chính xác hơn nhiều, nhất là tiếng Việt. Cần nhập Gemini API key bên dưới. Âm thanh được gửi tới Google khi bật. Mất mạng thì tự dùng mô hình trên máy.'
                  : 'Chính xác hơn nhiều, nhất là tiếng Việt. Âm thanh được gửi tới Google khi bật. Mất mạng hoặc bật chế độ offline thì tự dùng mô hình trên máy.'),
              value: s.onlineStt,
              onChanged: (v) => s.set('onlineStt', v),
            ),
          const Divider(),
          const Text('Nguồn mô hình AI Local (Tóm tắt & Tinh chỉnh)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 6),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            title: const Text('Bản tích hợp sẵn trong app (llama.cpp sidecar)'),
            subtitle: const Text('Tự động nạp file .gguf từ thư mục models/llm/ (ví dụ Qwen2.5-3B). Không cần cài thêm phần mềm.'),
            value: 'builtin',
            groupValue: _localAiProvider,
            onChanged: (v) {
              if (v == null) return;
              setState(() => _localAiProvider = v);
              s.set('localAiProvider', v);
            },
          ),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            title: const Text('Ollama / LM Studio / Nguồn AI ngoài (Khuyên dùng)'),
            subtitle: const Text('Dùng server AI có sẵn trên máy qua chuẩn OpenAI API. Tận dụng GPU và các mô hình lớn như Qwen2.5-7B, DeepSeek, Llama3.'),
            value: 'custom',
            groupValue: _localAiProvider,
            onChanged: (v) {
              if (v == null) return;
              setState(() => _localAiProvider = v);
              s.set('localAiProvider', v);
            },
          ),
          if (_localAiProvider == 'custom') ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 8),
              child: Card(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    TextField(
                      controller: _customEndpoint,
                      decoration: const InputDecoration(
                        labelText: 'API Endpoint URL',
                        hintText: 'http://127.0.0.1:11434/v1 (Ollama) hoặc http://127.0.0.1:1234/v1 (LM Studio)',
                      ),
                      onChanged: (v) => s.set('customLlmEndpoint', v),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _customModel,
                      decoration: const InputDecoration(
                        labelText: 'Tên mô hình (Model Name)',
                        hintText: 'qwen2.5:7b, qwen2.5:3b, llama3.2, deepseek-r1:8b',
                      ),
                      onChanged: (v) => s.set('customLlmModel', v),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      FilledButton.tonalIcon(
                        onPressed: _testingCustomLlm ? null : _testCustomLlm,
                        icon: _testingCustomLlm
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.bolt, size: 16),
                        label: const Text('Kiểm tra kết nối'),
                      ),
                      const SizedBox(width: 12),
                      if (_testStatus != null)
                        Expanded(
                          child: Text(
                            _testStatus!,
                            style: TextStyle(
                              fontSize: 12,
                              color: _testStatus!.startsWith('Lỗi') ? cs.error : cs.primary,
                            ),
                          ),
                        ),
                    ]),
                  ]),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          const SizedBox(height: 4),
          _hardwareTile(cs),
        ]);
  }

  Widget _hardwareTile(ColorScheme cs) {
    String gb(double? v) => v == null ? 'không đọc được' : '${v.toStringAsFixed(1)} GB';
    Widget row(IconData i, String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, size: 18, color: cs.outline),
            const SizedBox(width: 8),
            SizedBox(width: 90, child: Text(k, style: TextStyle(color: cs.outline))),
            Expanded(child: Text(v)),
          ]),
        );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(10)),
      child: FutureBuilder<(HardwareInfo, Recommendation)>(
        future: _hardware,
        builder: (_, snap) {
          if (!snap.hasData) {
            return const Row(children: [
              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 10),
              Text('Đang kiểm tra cấu hình máy...'),
            ]);
          }
          final (h, r) = snap.data!;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Cấu hình máy này', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            if (h.os.isNotEmpty) row(Icons.computer, 'Hệ điều hành', h.os),
            row(Icons.memory, 'RAM', '${gb(h.totalRamGb)} (đang trống ${gb(h.freeRamGb)})'),
            if (h.cpuName.isNotEmpty || h.cores > 0) row(Icons.developer_board, 'CPU', '${h.cpuName.isEmpty ? 'Bộ xử lý' : h.cpuName} · ${h.cores} luồng'),
            if (h.gpus.isNotEmpty) row(Icons.videogame_asset_outlined, 'Card đồ họa', h.gpus.join(', ')),
            if (h.freeDiskGb != null) row(Icons.storage, 'Ổ chứa mô hình', 'còn trống ${gb(h.freeDiskGb)}'),
            const Divider(height: 22),
            Text('Đề xuất: ${r.tier}', style: TextStyle(fontWeight: FontWeight.bold, color: cs.primary)),
            const SizedBox(height: 4),
            if (r.whisper.isNotEmpty) Text('• Nhận diện giọng nói: ${r.whisper}'),
            if (r.llm.isNotEmpty) Text('• Tóm tắt / tinh chỉnh: ${r.llm}'),
            for (final n in r.notes) Text('• $n', style: const TextStyle(color: Colors.orange)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (r.whisper.isNotEmpty)
              Builder(builder: (_) {
                final applied = (Platform.isWindows ? _model : _viModel) == r.whisper;
                return FilledButton.icon(
                  icon: Icon(applied ? Icons.check : Icons.auto_fix_high, size: 16),
                  label: Text(applied ? 'Đã áp dụng đề xuất' : 'Áp dụng đề xuất'),
                  onPressed: applied ? null : () => _applyRecommendation(r),
                );
              }),
              OutlinedButton.icon(
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Sao chép thông tin máy'),
                onPressed: () => _copyDebugInfo(h),
              ),
            ]),
          ]);
        },
      ),
    );
  }

  /// Switches the speech model to the recommended one (downloaded on the next recording if missing).
  void _applyRecommendation(Recommendation r) {
    s.set(Platform.isWindows ? 'englishModel' : 'vietnameseModel', r.whisper);
    setState(() {
      if (Platform.isWindows) {
        _model = r.whisper;
      } else {
        _viModel = r.whisper;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Đã chọn mô hình nhận diện ${r.whisper}. Mô hình sẽ được tải ở lần ghi âm kế tiếp nếu chưa có.')));
  }

  /// One block of text a user can paste to whoever helps them: version, device, models found.
  Future<void> _copyDebugInfo(HardwareInfo h) async {
    final ai = widget.engine.localAi;
    final v = (await PackageInfo.fromPlatform()).version;
    final text = [
      'Live Translation $v',
      'Hệ điều hành: ${h.os}',
      'RAM: ${h.totalRamGb?.toStringAsFixed(1)} GB (trống ${h.freeRamGb?.toStringAsFixed(1)} GB)',
      'CPU: ${h.cpuName} (${h.cores} luồng)',
      'GPU: ${h.gpus.join(', ')}',
      'Mô hình nhận diện: ${Platform.isWindows ? s.englishModel : s.vietnameseModel}',
      'Bộ dịch offline: ${ai.translator.available ? 'có' : 'chưa có'} · AI tóm tắt: ${ai.llm.available ? ai.llm.modelName : 'chưa có'}',
      'Chế độ offline: ${s.offlineMode ? 'bật' : 'tắt'} · Có mạng: ${widget.engine.network.online.value}',
      'Thư mục models: ${await primaryModelDir().catchError((_) => '?')}',
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã sao chép thông tin máy. Dán vào tin nhắn để gửi cho người hỗ trợ.')));
  }

  Future<void> _downloadTranslator() async {
    setState(() {
      _downloadingTranslator = true;
      _dlStatus = 'Đang kết nối...';
      _dlProgress = null;
    });
    try {
      await ModelManager.ensureTranslator((status, [progress]) {
        if (!mounted) return;
        setState(() {
          _dlStatus = status;
          _dlProgress = progress;
        });
      });
      await widget.engine.init();
      if (mounted) setState(() => _dlStatus = 'Đã cài xong bộ dịch offline.');
    } catch (e) {
      if (mounted) setState(() => _dlStatus = 'Tải thất bại: $e');
    } finally {
      if (mounted) setState(() => _downloadingTranslator = false);
    }
  }

  Future<void> _openModelsFolder() async {
    try {
      final dir = await primaryModelDir();
      if (Platform.isWindows) {
        await Process.run('explorer.exe', [dir.replaceAll('/', '\\')]);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Thư mục models: $dir')));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Không thể mở thư mục: $e')));
      }
    }
  }

  /// Looks again in every models folder and reports what was found, so a user who just copied models in
  /// (from a USB stick, another drive...) sees the result without restarting the app.
  Future<void> _rescanModels() async {
    final scaffold = ScaffoldMessenger.of(context);
    await widget.engine.init();
    if (!mounted) return;
    final ai = widget.engine.localAi;
    setState(() {});
    final found = [if (ai.translator.available) 'bộ dịch envit5', if (ai.llm.available) 'AI tóm tắt'];
    scaffold.showSnackBar(SnackBar(
        content: Text(found.isEmpty
            ? 'Chưa thấy mô hình nào. Chép mô hình vào thư mục models (bấm "Mở thư mục models") rồi quét lại.'
            : 'Đã tìm thấy: ${found.join(', ')}.')));
  }

  void _showModelLinksDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => _ModelDownloadDialog(engine: widget.engine, onOpenFolder: _openModelsFolder),
    ).then((_) {
      if (mounted) setState(() {});
    });
  }

  /// Model list fetched live from Google (models are retired without notice, so no hard-coded names).
  Widget _geminiModelPicker() {
    if (s.geminiKey.isEmpty) {
      return const ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text('Mô hình Gemini'),
        subtitle: Text('Nhập API key để lấy danh sách mô hình từ Google.'),
      );
    }
    final pending = _geminiModels;
    if (pending == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.cloud_download_outlined),
          label: const Text('Lấy danh sách mô hình Gemini từ Google'),
          onPressed: () => setState(() => _geminiModels = GeminiModels.ranked(s.geminiKey, refresh: true)),
        ),
      );
    }
    return FutureBuilder<List<String>>(
      future: pending,
      builder: (context, snap) {
        if (!snap.hasData) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
        final models = snap.data!;
        final current = s.geminiModel;
        final value = current == geminiAuto || models.contains(current) ? current : geminiAuto;
        return Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: value,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Mô hình Gemini',
                helperText: value == geminiAuto
                    ? 'Tự động: chọn mô hình nhanh nhất còn hoạt động trong danh sách hiện tại của Google'
                    : 'Danh sách lấy trực tiếp từ Google (${models.length} mô hình dùng được)',
              ),
              items: [
                const DropdownMenuItem(value: geminiAuto, child: Text('Tự động (khuyên dùng)')),
                for (final m in models) DropdownMenuItem(value: m, child: Text(m)),
              ],
              onChanged: (v) => s.set('geminiModel', v ?? geminiAuto),
            ),
          ),
          IconButton(
            tooltip: 'Lấy lại danh sách từ Google',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _geminiModels = GeminiModels.ranked(s.geminiKey, refresh: true)),
          ),
        ]);
      },
    );
  }

  Widget _slider(String label, double value, double min, double max, int divisions, String key, {String Function(double)? fmt}) {
    return LayoutBuilder(builder: (context, c) {
      final valueText = fmt == null ? value.toStringAsFixed(0) : fmt(value);
      if (c.maxWidth < 420) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(label),
                  Text(valueText, style: const TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
              Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                divisions: divisions,
                label: valueText,
                onChanged: (v) => s.set(key, v),
              ),
            ],
          ),
        );
      }
      return Row(children: [
        SizedBox(width: 130, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: valueText,
            onChanged: (v) => s.set(key, v),
          ),
        ),
        SizedBox(width: 48, child: Text(valueText, textAlign: TextAlign.end)),
      ]);
    });
  }

  /// Mobile-specific audio settings (Gain boost & clean layout without Windows artifacts)
  Widget _mobileAudioSection() => _section(
        'Âm lượng & Micro di động',
        'Tối ưu hóa khả năng thu âm của micro điện thoại khi hội thoại song ngữ hoặc nghe bài giảng.',
        [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(children: [
              Icon(Icons.info_outline, size: 20, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Trên điện thoại, app sử dụng Micro ngoài để thu âm giọng nói trực tiếp. Hệ điều hành Android không hỗ trợ thu trực tiếp âm thanh phát ra từ app khác (như YouTube, Zoom, Netflix) vì lý do bảo mật riêng tư.',
                  style: TextStyle(fontSize: 12.5, height: 1.3),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<double>(
            initialValue: s.micGain,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Khuếch đại tín hiệu micro (Software Gain)',
              helperText: 'Tăng âm lượng số nếu đặt điện thoại cách xa 1–2m (mặc định 2.0x).',
            ),
            items: const [
              DropdownMenuItem(value: 1.0, child: Text('1.0x (Tiêu chuẩn không tăng)')),
              DropdownMenuItem(value: 1.5, child: Text('1.5x (Tăng nhẹ)')),
              DropdownMenuItem(value: 2.0, child: Text('2.0x (Khuyên dùng di động)')),
              DropdownMenuItem(value: 2.5, child: Text('2.5x (Tăng cao)')),
              DropdownMenuItem(value: 3.0, child: Text('3.0x (Tối đa - người nói ở xa)')),
            ],
            onChanged: (v) {
              if (v != null) s.micGain = v;
            },
          ),
        ],
      );

  /// Settings for the small always-on-top window that sits over Zoom/Teams, with a live preview.
  Widget _subtitleSection(BuildContext context) {
    final fg = Color(s.subTextColor);
    final weight = s.subBold ? FontWeight.w600 : FontWeight.w400;
    return _section('Phụ đề nổi trên Zoom', 'Màu chữ, màu nền, cỡ chữ và độ trong suốt của cửa sổ phụ đề. Xem trước ngay bên dưới.', [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Color(s.subBgColor).withValues(alpha: s.subOpacity),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: fg.withValues(alpha: 0.25), width: 1.2),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            'Chúng ta sẽ thảo luận ngân sách dự án.',
            style: TextStyle(
              color: fg,
              fontSize: s.subFont,
              fontWeight: weight,
              height: 1.3,
              shadows: [
                Shadow(
                  color: fg.computeLuminance() > 0.5 ? const Color(0xDD000000) : const Color(0xCCFFFFFF),
                  offset: const Offset(1, 1),
                  blurRadius: 2.5,
                ),
              ],
            ),
          ),
          if (s.subShowEnglish)
            Text(
              'We will discuss the project budget.',
              style: TextStyle(
                color: fg.withValues(alpha: 0.7),
                fontSize: s.subFont * 0.6,
                shadows: [
                  Shadow(
                    color: fg.computeLuminance() > 0.5 ? const Color(0xDD000000) : const Color(0xCCFFFFFF),
                    offset: const Offset(1, 1),
                    blurRadius: 2.5,
                  ),
                ],
              ),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in subtitlePresets)
          ActionChip(
            label: Text(p.name),
            avatar: CircleAvatar(
              backgroundColor: Color(p.bg),
              child: Icon(Icons.circle, size: 10, color: Color(p.text)),
            ),
            onPressed: () {
              s.set('subTextColor', p.text);
              s.set('subBgColor', p.bg);
            },
          ),
      ]),
      const SizedBox(height: 14),
      const Text('Màu chữ'),
      const SizedBox(height: 6),
      ColorSwatchRow(selected: s.subTextColor, onPick: (c) => s.set('subTextColor', c)),
      const SizedBox(height: 12),
      const Text('Màu nền'),
      const SizedBox(height: 6),
      ColorSwatchRow(selected: s.subBgColor, onPick: (c) => s.set('subBgColor', c)),
      const SizedBox(height: 8),
      _slider('Cỡ chữ', s.subFont, 16, 64, 24, 'subFont'),
      _slider('Độ trong suốt', s.subOpacity, 0.3, 1, 14, 'subOpacity', fmt: (v) => '${(v * 100).round()}%'),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Số dòng hiển thị:'),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [for (final n in [1, 2, 3, 4, 5]) ButtonSegment(value: n, label: Text('$n'))],
            selected: {s.subLines},
            onSelectionChanged: (v) => s.set('subLines', v.first),
          ),
        ],
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Chữ đậm'),
        value: s.subBold,
        onChanged: (v) => s.set('subBold', v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Hiện cả tiếng Anh nhỏ bên dưới'),
        value: s.subShowEnglish,
        onChanged: (v) => s.set('subShowEnglish', v),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: const Icon(Icons.restart_alt),
          label: const Text('Đặt lại mặc định'),
          onPressed: () {
            s.set('subTextColor', 0xFFFFFFFF);
            s.set('subBgColor', 0xFF111111);
            s.set('subFont', 26.0);
            s.set('subOpacity', 0.92);
            s.set('subLines', 3);
            s.set('subBold', true);
            s.set('subShowEnglish', false);
          },
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Text('Cài đặt', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 16),
          const UpdateCard(),
          if (Platform.isWindows) ...[
            _section('Nhận diện tiếng Anh (Whisper)', 'Chạy trên máy, miễn phí. Mô hình được tải về ở lần ghi âm kế tiếp sau khi đổi.', [
              for (final m in _englishModels)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(_model == m.$1 ? Icons.radio_button_checked : Icons.radio_button_off,
                      color: _model == m.$1 ? cs.primary : cs.outline),
                  title: Text(m.$2),
                  subtitle: Text(m.$3),
                  onTap: () {
                    setState(() => _model = m.$1);
                    s.set('englishModel', m.$1);
                  },
                ),
            ]),
            ListenableBuilder(listenable: s, builder: (_, _) => _offlineSection(context)),
            ListenableBuilder(listenable: s, builder: (_, _) => _subtitleSection(context)),
            _deviceSection(),
          ] else ...[
            _section('Mô hình nhận diện giọng nói (AI Offline)', 'Tự động nhận diện hai chiều Anh - Việt qua Micro điện thoại. Chạy offline trên máy.', [
              for (final m in _multilingualModels)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(_viModel == m.$1 ? Icons.radio_button_checked : Icons.radio_button_off,
                      color: _viModel == m.$1 ? cs.primary : cs.outline),
                  title: Text(m.$2),
                  subtitle: Text(m.$3),
                  onTap: () {
                    setState(() => _viModel = m.$1);
                    s.set('vietnameseModel', m.$1);
                  },
                ),
            ]),
            _mobileAudioSection(),
          ],
          _section('Tốc độ phản hồi & Chế độ Họp', null, [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Dịch siêu tốc (Phản hồi tức thì)'),
              subtitle: const Text(
                  'Cắt và dịch ngay sau ~450ms khi vừa dứt lời thay vì phải đợi 1 giây im lặng. '
                  'Giúp hội thoại mượt mà, nói xong là có bản dịch ngay lập tức.'),
              value: _fastResponse,
              onChanged: (v) {
                setState(() => _fastResponse = v);
                s.set('fastResponse', v);
              },
            ),
            const Divider(),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ghép câu thông minh (Nối câu ngắt dở)'),
              subtitle: const Text(
                  'Khi người nói tạm dừng lấy hơi giữa câu, app tự động ghép các đoạn ngắn thành câu hoàn chỉnh để dịch đúng ngữ pháp thay vì ngắt vụn.'),
              value: _stitchSentences,
              onChanged: (v) {
                setState(() => _stitchSentences = v);
                s.set('stitchSentences', v);
              },
            ),
            const Divider(),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Tôi đang đeo tai nghe'),
              subtitle: const Text(
                  'Tắt: khi loa đang phát, app bỏ qua tiếng micro để không dịch nhầm tiếng loa thành lời của bạn. '
                  'Bật: nghe được cả khi bạn nói chen ngang.'),
              value: _headphones,
              onChanged: (v) {
                setState(() => _headphones = v);
                s.set('headphones', v);
              },
            ),
          ]),
          _section(
              'Từ điển sửa lỗi',
              'Mỗi dòng một cặp "sai=đúng" để sửa từ nhận diện nhầm lặp đi lặp lại (tên người, thuật ngữ, giọng Ấn). '
                  'Áp dụng cho tiếng Anh trước khi dịch.',
              [
                TextField(
                  controller: _glossary,
                  minLines: 3,
                  maxLines: 8,
                  decoration: const InputDecoration(hintText: 'jira=Jira\nkubernetes=Kubernetes'),
                  onChanged: (v) => s.set('glossary', v),
                ),
              ]),
          _section('Độ nhạy micro: ${_micRms.round()}',
              'Dùng cho chế độ Họp online và Gặp mặt. Micro laptop nghe người ở xa rất nhỏ nên mặc định thấp. Bỏ sót lời nói nhỏ → kéo sang trái; nhiễu nền tạo chữ vô nghĩa → kéo sang phải. App còn tự nâng ngưỡng theo độ ồn của phòng và tự khuếch đại tiếng nhỏ trước khi nhận diện.',
              [
                Slider(
                  value: _micRms.clamp(30, 400),
                  min: 30,
                  max: 400,
                  divisions: 37,
                  label: _micRms.round().toString(),
                  onChanged: (v) => setState(() => _micRms = v),
                  onChangeEnd: (v) => s.set('micRms', v),
                ),
              ]),
          _section('Độ nhạy tiếng nói: ${_rms.round()}', 'Nhiễu nền tạo chữ vô nghĩa → kéo sang phải. Nói nhỏ bị bỏ sót → kéo sang trái.', [
            Slider(
              value: _rms,
              min: 80,
              max: 800,
              divisions: 36,
              label: _rms.round().toString(),
              onChanged: (v) => setState(() => _rms = v),
              onChangeEnd: (v) => s.set('speechRms', v),
            ),
          ]),
          _section('Gemini (tuỳ chọn)',
              'Dùng để tinh chỉnh bản dịch và tóm tắt, không dùng cho nhận diện trực tiếp. Gemini có gói miễn phí tại aistudio.google.com/apikey', [
            TextField(
              controller: _gemini,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Gemini API key'),
              onChanged: (v) {
                s.set('geminiKey', v.trim());
                _geminiModels = null; // the list belongs to the old key; fetched again on demand
              },
              onEditingComplete: () => setState(() => FocusScope.of(context).unfocus()),
            ),
            const SizedBox(height: 10),
            _geminiModelPicker(),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Tự động tinh chỉnh bản dịch bằng Gemini'),
              subtitle: const Text(
                  'Cứ khoảng 45 giây, Gemini sửa lỗi nhận diện (giọng Ấn, từ chuyên ngành) và viết lại bản dịch rõ nghĩa hơn cho các câu đã qua. '
                  'Chậm (10–30 giây) nên chạy nền; câu đã sửa có biểu tượng ✨. Khi dừng, file được lưu lại với bản đã sửa.'),
              value: s.refine,
              onChanged: (v) => s.set('refine', v),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _claude,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Anthropic API key (dự phòng, trả phí)'),
              onChanged: (v) => s.set('anthropicKey', v.trim()),
            ),
          ]),
          Text(
            'Âm thanh được nhận diện ngay trên máy và không bị gửi đi. Chỉ phần văn bản được gửi tới Google để dịch '
            '(và tới Gemini/Claude khi bạn bấm Tóm tắt).',
            style: TextStyle(color: cs.outline, fontSize: 12),
          ),
        ]),
      ),
    );
  }
}


/// Lists the offline models. Each one shows "Đã có" when installed, otherwise a download button, so nobody
/// has to know where to fetch a file or which folder to drop it in.
class _ModelDownloadDialog extends StatefulWidget {
  const _ModelDownloadDialog({required this.engine, required this.onOpenFolder});
  final Engine engine;
  final VoidCallback onOpenFolder;

  @override
  State<_ModelDownloadDialog> createState() => _ModelDownloadDialogState();
}

class _ModelDownloadDialogState extends State<_ModelDownloadDialog> {
  final _have = <String, bool>{};
  String? _busy; // key of the item being downloaded
  String _status = '';
  double? _progress;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final r = {
      'translator': await ModelManager.hasTranslator(),
      'llm': await ModelManager.hasLlmModel(),
      'llama': await ModelManager.hasLlamaServer(),
    };
    if (!mounted) return;
    setState(() => _have
      ..clear()
      ..addAll(r));
  }

  Future<void> _download(String key, Future<void> Function(void Function(String, [double?])) job) async {
    setState(() {
      _busy = key;
      _status = 'Đang kết nối...';
      _progress = null;
      _error = null;
    });
    try {
      await job((st, [p]) {
        if (!mounted) return;
        setState(() {
          _status = st;
          _progress = p;
        });
      });
      await widget.engine.init();
    } catch (e) {
      if (mounted) setState(() => _error = 'Tải thất bại: $e');
    } finally {
      if (mounted) setState(() => _busy = null);
      await _refresh();
    }
  }

  Widget _item(String key, String title, String desc, String dest, Future<void> Function(void Function(String, [double?])) job) {
    final have = _have[key];
    final busy = _busy == key;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
        const SizedBox(height: 2),
        Text(desc, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        const SizedBox(height: 6),
        if (have == null)
          const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
        else if (busy)
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            LinearProgressIndicator(value: _progress),
            const SizedBox(height: 4),
            Text(_status, style: const TextStyle(fontSize: 11.5)),
          ])
        else if (have)
          const Row(children: [
            Icon(Icons.check_circle, size: 18, color: Colors.green),
            SizedBox(width: 6),
            Text('Đã có trên máy', style: TextStyle(fontSize: 12.5, color: Colors.green)),
          ])
        else
          FilledButton.tonalIcon(
            icon: const Icon(Icons.download, size: 18),
            label: const Text('Tải về'),
            onPressed: _busy != null ? null : () => _download(key, job),
          ),
        Text('Lưu tại: $dest', style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(children: [
        Icon(Icons.download, color: Colors.blue),
        SizedBox(width: 8),
        Text('Tải mô hình Offline'),
      ]),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Để chạy hoàn toàn ngoại tuyến (mất mạng hoặc không dùng API key), bấm "Tải về" ở mục nào chưa có. '
                'Ứng dụng tự tải, giải nén và đặt đúng thư mục.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 14),
              _item('translator', '1. Bộ dịch Anh ⇄ Việt (VietAI envit5)', 'Dịch trực tiếp hai chiều, khoảng 280 MB.',
                  'models/envit5 + models/translator', ModelManager.ensureTranslator),
              const SizedBox(height: 14),
              _item('llm', '2. AI Tóm tắt / Tinh chỉnh (Qwen2.5-3B)', 'Tóm tắt tiếng Việt mượt mà, khoảng 2,1 GB (tải lâu hơn).',
                  'models/llm', ModelManager.ensureLlmModel),
              const SizedBox(height: 14),
              _item('llama', '3. Engine chạy AI trên CPU (llama.cpp)', 'Phần chạy mô hình ở mục 2, khoảng 10–30 MB.',
                  'models/llama', ModelManager.ensureLlamaServer),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(fontSize: 12, color: Colors.red)),
              ],
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                ),
                child: const Row(children: [
                  Icon(Icons.info_outline, size: 18, color: Colors.amber),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Mẹo: có card đồ họa thì có thể dùng Ollama / LM Studio (tùy chọn bên dưới) thay cho mục 2 và 3.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.folder_open, size: 16),
          label: const Text('Mở thư mục models'),
          onPressed: _busy != null ? null : widget.onOpenFolder,
        ),
        FilledButton(
          onPressed: _busy != null ? null : () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
      ],
    );
  }
}
