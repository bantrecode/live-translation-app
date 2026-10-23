import 'package:flutter/material.dart';

import '../core/audio_capture.dart';
import '../core/engine.dart';
import '../core/gemini.dart';
import '../core/segmenter.dart' show levelMeter;
import '../core/services.dart';
import 'subtitle_style.dart';

const _englishModels = [
  ('base.en', 'Nhanh', 'Tiếng Anh rõ, máy yếu · tải ~210 MB'),
  ('small.en', 'Cân bằng', 'Đa số trường hợp · tải ~640 MB'),
  ('distil-large-v3.5', 'Chính xác nhất (khuyên dùng)', 'Giọng Ấn Độ / khó nghe. Đo trên máy phát triển: ~2,4 giây/câu so với ~1,7 giây của small.en · tải ~530 MB'),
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
  late var _rms = widget.settings.speechRms;
  late var _micRms = widget.settings.micRms;
  late var _headphones = widget.settings.headphones;
  late var _fastResponse = widget.settings.fastResponse;

  Settings get s => widget.settings;

  late var _devices = _loadDevices();

  // microphone check: loudest level heard per device id, while the user says a few words
  Map<String, double>? _micResults;
  var _micTesting = false;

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
    final cs = Theme.of(context).colorScheme;
    final busy = widget.engine.state != EngineState.idle;
    ({String text, Color color}) verdict(double rms) {
      if (rms < 0) return (text: 'Không mở được', color: cs.error);
      if (rms < 30) return (text: 'Không có tín hiệu', color: cs.error);
      if (rms < 120) return (text: 'Rất nhỏ: tăng âm lượng micro trong Windows hoặc lại gần hơn', color: Colors.orange);
      return (text: 'Tốt', color: Colors.green);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FilledButton.tonalIcon(
        icon: _micTesting
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.mic),
        label: Text(_micTesting ? 'Đang nghe... hãy nói liên tục' : 'Kiểm tra micro (nói thử, mỗi micro nghe 3 giây)'),
        onPressed: (_micTesting || busy || mics.isEmpty) ? null : () => _runMicCheck(mics),
      ),
      if (busy)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Dừng ghi âm trước khi kiểm tra micro.', style: TextStyle(color: cs.outline, fontSize: 12)),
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
                const SizedBox(height: 8),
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
                const SizedBox(height: 4),
                Text(hint, style: TextStyle(color: Theme.of(context).colorScheme.outline)),
              ],
              const SizedBox(height: 8),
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

  /// Offline toolkit: what is installed, and the "offline only" switch.
  Widget _offlineSection(BuildContext context) {
    final ai = widget.engine.localAi;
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
              ai.translator.available ? 'Sẵn sàng · ~0,2 giây/câu' : 'Chưa cài. Dùng bản cài đặt đầy đủ (kèm mô hình) hoặc xem Hướng dẫn cài đặt.'),
          _status(ai.llm.available, 'AI tóm tắt / tinh chỉnh',
              ai.llm.available ? 'Sẵn sàng · ${ai.llm.modelName}' : 'Chưa cài. Dùng bản cài đặt đầy đủ (kèm mô hình) hoặc xem Hướng dẫn cài đặt.'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Chế độ offline'),
            subtitle: const Text('Chỉ dùng mô hình trên máy. Không gửi văn bản tới Google hay Gemini. Kém chính xác hơn chế độ trực tuyến.'),
            value: s.offlineMode,
            onChanged: (v) => s.set('offlineMode', v),
          ),
        ]);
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
    return Row(children: [
      SizedBox(width: 150, child: Text(label)),
      Expanded(
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          label: fmt == null ? value.toStringAsFixed(0) : fmt(value),
          onChanged: (v) => s.set(key, v),
        ),
      ),
      SizedBox(width: 48, child: Text(fmt == null ? value.toStringAsFixed(0) : fmt(value), textAlign: TextAlign.end)),
    ]);
  }

  /// Settings for the small always-on-top window that sits over Zoom/Teams, with a live preview.
  Widget _subtitleSection(BuildContext context) {
    final fg = Color(s.subTextColor);
    final weight = s.subBold ? FontWeight.w600 : FontWeight.w400;
    return _section('Phụ đề nổi trên Zoom', 'Màu chữ, màu nền, cỡ chữ và độ trong suốt của cửa sổ phụ đề. Xem trước ngay bên dưới.', [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Color(s.subBgColor), borderRadius: BorderRadius.circular(10)),
        child: Opacity(
          opacity: s.subOpacity,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Chúng ta sẽ thảo luận ngân sách dự án.',
                style: TextStyle(color: fg, fontSize: s.subFont, fontWeight: weight, height: 1.3)),
            if (s.subShowEnglish)
              Text('We will discuss the project budget.',
                  style: TextStyle(color: fg.withValues(alpha: 0.6), fontSize: s.subFont * 0.6)),
          ]),
        ),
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
      Row(children: [
        const SizedBox(width: 150, child: Text('Số dòng hiển thị')),
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: [for (final n in [1, 2, 3, 4, 5]) ButtonSegment(value: n, label: Text('$n'))],
          selected: {s.subLines},
          onSelectionChanged: (v) => s.set('subLines', v.first),
        ),
      ]),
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
          _section('Nhận diện tiếng Anh', 'Chạy trên máy, miễn phí. Mô hình được tải về ở lần ghi âm kế tiếp sau khi đổi.', [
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
