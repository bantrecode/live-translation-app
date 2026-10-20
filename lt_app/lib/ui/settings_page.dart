import 'package:flutter/material.dart';

import '../core/services.dart';

const _englishModels = [
  ('base.en', 'Nhanh', 'Tiếng Anh dễ nghe, máy yếu · tải ~210 MB'),
  ('small.en', 'Cân bằng (mặc định)', 'Đa số trường hợp · tải ~640 MB'),
  ('distil-large-v3.5', 'Chính xác nhất', 'Giọng Ấn Độ / khó nghe. Chậm hơn, cần máy mạnh · tải ~530 MB'),
];

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.settings});
  final Settings settings;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final _gemini = TextEditingController(text: widget.settings.geminiKey);
  late final _claude = TextEditingController(text: widget.settings.anthropicKey);
  late var _model = widget.settings.englishModel;
  late var _rms = widget.settings.speechRms;
  late var _headphones = widget.settings.headphones;

  Settings get s => widget.settings;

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
          _section('Chế độ Họp', null, [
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
          _section('Tóm tắt bằng AI (tuỳ chọn)', 'Cần một trong hai key. Gemini có gói miễn phí tại aistudio.google.com/apikey', [
            TextField(
              controller: _gemini,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Gemini API key'),
              onChanged: (v) => s.set('geminiKey', v.trim()),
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
