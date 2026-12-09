import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/config/config.dart';
import '../../core/data/services.dart';
import '../../core/engine/engine.dart';
import '../theme/theme.dart';
import '../widgets/common.dart';

class LivePage extends StatefulWidget {
  const LivePage({
    super.key,
    required this.settings,
    required this.engine,
    required this.onMini,
    this.onOcr,
    this.isOcrActive = false,
  });
  final VoidCallback? onOcr;
  final Settings settings;
  final Engine engine;
  final VoidCallback onMini;
  final bool isOcrActive;
  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  final _scroll = ScrollController();
  late var _mode = widget.settings.mode;
  late var _font = widget.settings.fontSize;
  late var _showOriginal = widget.settings.showOriginal;
  late bool _hideStudyNotice = widget.settings.hideStudyNotice;
  late bool _hideFaceNotice = widget.settings.hideFaceNotice;
  bool _showNoticeManual = false;
  var _follow = true;
  Timer? _ticker;

  Engine get e => widget.engine;
  bool get _isDesktop => Platform.isWindows;

  @override
  void initState() {
    super.initState();
    _loadFolders();
    e.addListener(_onEngine);
    e.draftText.addListener(_onEngine);
    e.draftTranslation.addListener(_onEngine);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (e.state == EngineState.running && mounted) setState(() {});
    });
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final atEnd = _scroll.position.maxScrollExtent - _scroll.offset < 80;
      if (atEnd != _follow) setState(() => _follow = atEnd);
    });
  }

  void _onEngine() {
    if (!mounted) return;
    setState(() {});
    if (_follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    e.removeListener(_onEngine);
    e.draftText.removeListener(_onEngine);
    e.draftTranslation.removeListener(_onEngine);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (e.state == EngineState.running) {
      await e.stop();
    } else {
      await widget.settings.set('mode', _mode.name);
      await e.start(mode: _mode);
    }
  }

  void _setFont(double v) {
    setState(() => _font = v.clamp(14, 36));
    widget.settings.set('fontSize', _font);
  }

  String get _clock {
    final s = e.elapsed.toInt();
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final running = e.state == EngineState.running;
    final loading = e.state == EngineState.loading;
    final hasDraft = e.draftText.value.isNotEmpty;
    final itemCount = e.lines.length + (hasDraft ? 1 : 0);
    return Column(children: [
      _header(context, running, loading),
      ..._notices(),
      Expanded(
        child: Stack(children: [
          itemCount == 0
              ? _empty(context, running, loading)
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                  itemCount: itemCount,
                  itemBuilder: (_, i) => i < e.lines.length
                      ? _Bubble(e.lines[i], _font, _showOriginal, mode: _mode, onRename: _rename)
                      : _DraftBubble(e.draftText.value, e.draftTranslation.value, _font, _showOriginal),
                ),
          if (!_follow && itemCount > 0)
            Positioned(
              right: 28,
              bottom: 12,
              child: FloatingActionButton.small(
                elevation: 2,
                onPressed: () {
                  setState(() => _follow = true);
                  _scroll.jumpTo(_scroll.position.maxScrollExtent);
                },
                child: const Icon(Icons.keyboard_double_arrow_down),
              ),
            ),
        ]),
      ),
      _dock(context, running, loading),
    ]);
  }

  Future<void> _rename(Line line) async {
    if (line.speaker == 0) return;
    final ctrl = TextEditingController(text: e.speakerName(line.speaker));
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Đặt tên cho Người ${line.speaker}'),
        content: TextField(controller: ctrl, autofocus: true, onSubmitted: (v) => Navigator.pop(ctx, v), decoration: const InputDecoration(hintText: 'Ví dụ: Anh Nam')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Lưu')),
        ],
      ),
    );
    if (name != null) e.renameSpeaker(line.speaker, name);
  }

  // ---------------------------------------------------------------- header

  Widget _header(BuildContext context, bool running, bool loading) {
    final cs = Theme.of(context).colorScheme;
    final busy = running || loading;
    final modes = _isDesktop
        ? <({Mode value, IconData icon, String label})>[
            (value: Mode.study, icon: Icons.school_outlined, label: 'Học'),
            (value: Mode.meeting, icon: Icons.groups_outlined, label: 'Họp online'),
            (value: Mode.faceToFace, icon: Icons.people_alt_outlined, label: 'Gặp mặt'),
          ]
        : <({Mode value, IconData icon, String label})>[
            (value: Mode.faceToFace, icon: Icons.people_alt_outlined, label: 'Gặp mặt 2 chiều'),
            (value: Mode.study, icon: Icons.mic_external_on_outlined, label: 'Nghe giảng'),
          ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          PillSelector<Mode>(
            items: modes,
            value: _mode,
            onChanged: busy
                ? null
                : (m) {
                    setState(() => _mode = m);
                    widget.settings.set('mode', m.name);
                  },
          ),
          IconButton(
            tooltip: 'Hướng dẫn cho chế độ này',
            icon: Icon(Icons.info_outline, size: 20, color: _showNoticeManual ? cs.primary : cs.outline),
            onPressed: () => setState(() => _showNoticeManual = !_showNoticeManual),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: e.network.online,
            builder: (_, online, _) {
              final offline = widget.settings.offlineMode || !online;
              return StatusChip(
                icon: offline ? Icons.cloud_off_outlined : Icons.cloud_done_outlined,
                label: offline ? 'Offline' : 'Trực tuyến',
                color: offline ? ocrColor : const Color(0xFF34D399),
                tooltip: widget.settings.offlineMode
                    ? 'Chế độ offline: chỉ dùng mô hình trên máy. Chạm để chuyển sang trực tuyến.'
                    : online
                        ? 'Có mạng: dịch bằng Google, tinh chỉnh bằng Gemini'
                            '${Platform.isAndroid && widget.settings.onlineStt ? (widget.settings.geminiKey.isEmpty ? ', nhận diện giọng nói cần Gemini API key (Cài đặt)' : ', nhận diện giọng nói bằng Gemini') : ''}'
                            '. Chạm để chuyển sang offline.'
                        : 'Không có mạng: tự dùng mô hình ngoại tuyến',
                onTap: () async {
                  await widget.settings.set('offlineMode', !widget.settings.offlineMode);
                  if (mounted) setState(() {});
                },
              );
            },
          ),
          if (_isDesktop)
            StatusChip(
              icon: widget.settings.turbo ? Icons.bolt : Icons.bolt_outlined,
              label: widget.settings.turbo ? 'Siêu tốc' : 'Cân bằng',
              color: widget.settings.turbo ? brandB : null,
              tooltip: busy
                  ? 'Dừng phiên hiện tại để đổi tốc độ'
                  : 'Siêu tốc: hiện chữ + dịch ngay khi người ta nói (bỏ Whisper, kém chính xác hơn).\n'
                      'Cân bằng: chữ hiện ngay, Whisper sửa lại cho chính xác.',
              onTap: busy
                  ? null
                  : () async {
                      await widget.settings.set('turbo', !widget.settings.turbo);
                      if (mounted) setState(() {});
                    },
            ),
          StatusChip(
            icon: widget.settings.detectSpeakers ? Icons.record_voice_over : Icons.voice_over_off_outlined,
            label: widget.settings.detectSpeakers ? 'Tách người nói' : 'Không tách',
            color: widget.settings.detectSpeakers ? meColor : null,
            tooltip: busy
                ? 'Dừng phiên hiện tại để đổi'
                : 'Phân biệt 2–4 người nói bằng giọng: nhãn Người 1, Người 2… được lưu vào bản ghi (bấm tên trong khung chat để đổi tên)',
            onTap: busy
                ? null
                : () async {
                    await widget.settings.set('detectSpeakers', !widget.settings.detectSpeakers);
                    if (mounted) setState(() {});
                  },
          ),
          if (running && !e.paused && e.lastLatencyMs > 0)
            StatusChip(
              icon: Icons.timer_outlined,
              label: '${(e.lastLatencyMs / 1000).toStringAsFixed(1)} s',
              color: e.lastLatencyMs < 1500 ? const Color(0xFF34D399) : (e.lastLatencyMs < 3500 ? ocrColor : liveColor),
              tooltip: 'Thời gian nhận diện câu gần nhất (sau khi người nói dứt câu)',
            ),
          if (widget.isOcrActive) const StatusChip(icon: Icons.crop_free, label: 'Đang quét OCR', color: ocrColor),
          const SizedBox(width: 4),
          PopupMenuButton<String>(
            tooltip: 'Hiển thị',
            icon: const Icon(Icons.text_fields),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'bigger', child: ListTile(dense: true, leading: Icon(Icons.text_increase), title: Text('Tăng cỡ chữ'))),
              const PopupMenuItem(value: 'smaller', child: ListTile(dense: true, leading: Icon(Icons.text_decrease), title: Text('Giảm cỡ chữ'))),
              PopupMenuItem(
                value: 'orig',
                child: ListTile(
                  dense: true,
                  leading: Icon(_showOriginal ? Icons.subtitles_off_outlined : Icons.subtitles_outlined),
                  title: Text(_showOriginal ? 'Ẩn bản gốc' : 'Hiện bản gốc'),
                ),
              ),
            ],
            onSelected: (v) {
              switch (v) {
                case 'bigger':
                  _setFont(_font + 2);
                case 'smaller':
                  _setFont(_font - 2);
                case 'orig':
                  setState(() => _showOriginal = !_showOriginal);
                  widget.settings.set('showOriginal', _showOriginal);
              }
            },
          ),
          if (_isDesktop) ...[
            IconButton.filledTonal(
              tooltip: 'Phụ đề nổi trên Zoom',
              icon: const Icon(Icons.picture_in_picture_alt_outlined),
              onPressed: widget.onMini,
            ),
            if (widget.onOcr != null)
              IconButton.filledTonal(
                tooltip: widget.isOcrActive ? 'Đang mở khung OCR (nhấn để đóng)' : 'Dịch ô chat Teams/Zoom (khung quét độc lập)',
                style: widget.isOcrActive ? IconButton.styleFrom(backgroundColor: cs.primary, foregroundColor: cs.onPrimary) : null,
                icon: Icon(widget.isOcrActive ? Icons.crop_free : Icons.crop_free_outlined),
                onPressed: widget.onOcr,
              ),
          ],
        ],
      ),
    );
  }

  // --------------------------------------------------------------- notices

  List<Widget> _notices() {
    final out = <Widget>[];
    if (e.micWarning.isNotEmpty) out.add(_notice(e.micWarning, ocrColor, Icons.mic_off));
    if (_isDesktop && _mode == Mode.meeting && !widget.settings.headphones) {
      out.add(_notice(
          'Họp online: nên đeo tai nghe. Nếu dùng loa ngoài, app sẽ bỏ qua micro khi loa đang phát '
          '(Cài đặt → bật "đang đeo tai nghe" nếu bạn dùng tai nghe).',
          ocrColor,
          Icons.headphones));
    }
    if (_isDesktop && _mode == Mode.faceToFace) {
      out.add(_notice(
          'Gặp mặt: đặt laptop giữa hai người, cách mỗi người 0,5–1 m, nơi yên tĩnh. App tự nhận ra tiếng Anh '
          '(dịch sang Việt) và tiếng Việt (dịch sang Anh) của từng câu.',
          partnerColor,
          Icons.people_alt_outlined));
    }
    if (!_isDesktop && _mode == Mode.faceToFace && (!_hideFaceNotice || _showNoticeManual)) {
      out.add(_notice(
          'Hội thoại 2 chiều: đặt điện thoại giữa hai người (cách 0,5–1 m). App tự nhận diện Anh/Việt qua micro để dịch trực tiếp.',
          partnerColor,
          Icons.phone_android, onClose: () {
        setState(() {
          _hideFaceNotice = true;
          _showNoticeManual = false;
        });
        widget.settings.hideFaceNotice = true;
      }));
    }
    if (!_isDesktop && _mode == Mode.study && (!_hideStudyNotice || _showNoticeManual)) {
      out.add(_notice(
          'Ứng dụng thu bài giảng qua micro điện thoại. Android không cho thu âm thanh nội bộ của app khác (YouTube, Zoom...).',
          ocrColor,
          Icons.info_outline, onClose: () {
        setState(() {
          _hideStudyNotice = true;
          _showNoticeManual = false;
        });
        widget.settings.hideStudyNotice = true;
      }));
    }
    return out;
  }

  Widget _notice(String text, Color color, IconData icon, {VoidCallback? onClose}) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.35))),
          if (onClose != null)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onClose,
              child: Padding(padding: const EdgeInsets.all(2), child: Icon(Icons.close, size: 16, color: color)),
            ),
        ]),
      );

  // ----------------------------------------------------------------- empty

  Widget _empty(BuildContext context, bool running, bool loading) {
    final cs = Theme.of(context).colorScheme;
    final p = Palette.of(context);
    if (running || loading) {
      final progress = e.downloadProgress;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (loading)
              SizedBox(
                width: 260,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(value: progress, minHeight: 8),
                ),
              )
            else
              const PulseDot(size: 16),
            const SizedBox(height: 18),
            Text(
              loading ? e.status : 'Đang nghe… bản dịch sẽ hiện ở đây ngay khi có người nói',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.textDim, height: 1.4, fontSize: 15),
            ),
            if (loading && progress != null) ...[
              const SizedBox(height: 6),
              Text('${(progress * 100).toInt()}%', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
            ],
          ]),
        ),
      );
    }

    Widget step(IconData i, String t) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
              child: Icon(i, size: 18, color: cs.primary),
            ),
            const SizedBox(width: 12),
            Expanded(child: Padding(padding: const EdgeInsets.only(top: 6), child: Text(t, style: const TextStyle(fontSize: 14, height: 1.3)))),
          ]),
        );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                gradient: brandGradient,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [BoxShadow(color: brandA.withValues(alpha: 0.45), blurRadius: 30, offset: const Offset(0, 10))],
              ),
              child: const Icon(Icons.translate_rounded, size: 38, color: Colors.white),
            ),
            const SizedBox(height: 22),
            Text('Dịch trực tiếp', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('Nghe tiếng Anh, thấy tiếng Việt gần như tức thì', style: TextStyle(color: p.textDim)),
            const SizedBox(height: 22),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (_mode == Mode.faceToFace) ...[
                    step(_isDesktop ? Icons.laptop_mac : Icons.phone_android,
                        _isDesktop ? 'Đặt laptop giữa hai người, cách mỗi người 0,5–1 m' : 'Đặt điện thoại giữa hai người, cách 0,5–1 m'),
                    step(Icons.volume_off_outlined, 'Chọn nơi yên tĩnh, tắt nhạc và quạt gió nếu được'),
                    step(Icons.swap_horiz, 'Tự nghe hai chiều: Anh → Việt và Việt → Anh'),
                  ] else ...[
                    step(_isDesktop ? Icons.headphones : Icons.mic,
                        _isDesktop ? 'Đeo tai nghe để micro không thu lại tiếng loa' : 'Đặt điện thoại gần người nói hoặc nguồn âm thanh'),
                    step(_isDesktop ? Icons.videocam_outlined : Icons.translate,
                        _isDesktop ? 'Mở bài giảng Zoom / Teams / YouTube' : 'App nhận diện giọng nói và dịch trực tiếp'),
                  ],
                  step(Icons.play_circle_outline, 'Bấm nút micro bên dưới để bắt đầu'),
                  if (_isDesktop) step(Icons.picture_in_picture_alt_outlined, 'Dùng phụ đề nổi để đọc ngay trên màn hình Zoom'),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ dock

  Widget _dock(BuildContext context, bool running, bool loading) {
    final cs = Theme.of(context).colorScheme;
    final p = Palette.of(context);
    final showSys = _isDesktop && _mode != Mode.faceToFace;
    final showMic = !_isDesktop || _mode != Mode.study;
    final status = loading || !running
        ? e.status
        : e.paused
            ? 'Đã tạm dừng'
            : '${e.lines.length} câu · dịch: ${e.translateEngine == 'local' ? 'offline (envit5)' : 'Google'}'
                '${e.refineNote.isEmpty ? '' : ' · ${e.refineNote}'}';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.border),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Row(children: [
        if (running) ...[
          const PulseDot(),
          const SizedBox(width: 10),
          Text(_clock, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, fontFeatures: [FontFeature.tabularFigures()])),
          const SizedBox(width: 16),
        ],
        if (!running && !loading) ...[
          _folderPicker(),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(status, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.textDim, fontSize: 12.5, height: 1.3)),
        ),
        const SizedBox(width: 12),
        if (running && !e.paused) ...[
          if (showSys) _meter('Loa', e.levels['sys']!, partnerColor),
          if (showSys && showMic) const SizedBox(width: 12),
          if (showMic) _meter('Mic', e.levels['mic']!, meColor),
          const SizedBox(width: 14),
        ],
        if (running) ...[
          IconButton.outlined(
            tooltip: e.paused ? 'Tiếp tục' : 'Tạm dừng',
            icon: Icon(e.paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
            onPressed: e.togglePause,
          ),
          const SizedBox(width: 10),
        ],
        _RecordButton(running: running, loading: loading, onTap: _toggle, errorColor: cs.error),
      ]),
    );
  }

  /// "Lưu vào: Netgear" chip: choose the folder before recording so the recording lands there by itself.
  Widget _folderPicker() {
    final cs = Theme.of(context).colorScheme;
    final current = widget.settings.recordFolder;
    return PopupMenuButton<String>(
      tooltip: 'Chọn thư mục lưu bản ghi',
      onOpened: _loadFolders,
      onSelected: (v) async {
        var name = v;
        if (v == '@@new') {
          name = safeFolderName(await _askFolderName() ?? '');
          if (name.isEmpty) return;
        }
        await widget.settings.set('recordFolder', name == '@@root' ? '' : name);
        if (mounted) setState(() {});
      },
      itemBuilder: (_) {
        return [
          PopupMenuItem(value: '@@root', child: Text('Danh sách chung', style: TextStyle(fontWeight: current.isEmpty ? FontWeight.w800 : FontWeight.w400))),
          for (final n in _knownFolders)
            PopupMenuItem(value: n, child: Row(children: [
              const Icon(Icons.folder_outlined, size: 18),
              const SizedBox(width: 8),
              Text(n, style: TextStyle(fontWeight: n == current ? FontWeight.w800 : FontWeight.w400)),
            ])),
          const PopupMenuDivider(),
          const PopupMenuItem(value: '@@new', child: Row(children: [Icon(Icons.create_new_folder_outlined, size: 18), SizedBox(width: 8), Text('Thư mục mới…')])),
        ];
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(border: Border.all(color: cs.outlineVariant), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.folder_outlined, size: 16),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 110),
            child: Text(current.isEmpty ? 'Chung' : current, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
          ),
          const Icon(Icons.arrow_drop_down, size: 18),
        ]),
      ),
    );
  }

  var _knownFolders = <String>[];

  Future<void> _loadFolders() async {
    final root = await recordsDir();
    final names = root.listSync().whereType<Directory>().map((d) => d.uri.pathSegments.where((x) => x.isNotEmpty).last).toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (mounted) setState(() => _knownFolders = names);
  }

  Future<String?> _askFolderName() {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thư mục mới'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ví dụ: Netgear, Dante, Khách hàng ABC'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Tạo')),
        ],
      ),
    );
  }

  Widget _meter(String label, ValueNotifier<double> level, Color color) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LevelBars(level: level, color: color, bars: 12, height: 20),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w700)),
        ],
      );
}

/// Big round start/stop button with a soft glow.
class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.running, required this.loading, required this.onTap, required this.errorColor});
  final bool running, loading;
  final VoidCallback onTap;
  final Color errorColor;

  @override
  Widget build(BuildContext context) {
    final glow = running ? errorColor : brandA;
    return Tooltip(
      message: loading ? 'Đang chuẩn bị…' : running ? 'Dừng và lưu bản ghi' : 'Bắt đầu dịch',
      child: GestureDetector(
        onTap: loading ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: running ? LinearGradient(colors: [errorColor, errorColor.withValues(alpha: 0.8)]) : brandGradient,
            boxShadow: [BoxShadow(color: glow.withValues(alpha: loading ? 0.1 : 0.5), blurRadius: 20, offset: const Offset(0, 6))],
          ),
          child: loading
              ? const Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white))
              : Icon(running ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white, size: 30),
        ),
      ),
    );
  }
}

/// The sentence being spoken right now: streaming words and their live translation. It is replaced by a
/// normal bubble once the sentence ends.
class _DraftBubble extends StatelessWidget {
  const _DraftBubble(this.original, this.translated, this.fontSize, this.showOriginal);
  final String original, translated;
  final double fontSize;
  final bool showOriginal;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          decoration: BoxDecoration(
            color: liveColor.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: liveColor.withValues(alpha: 0.35)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(mainAxisSize: MainAxisSize.min, children: [
              PulseDot(size: 8),
              SizedBox(width: 8),
              Text('ĐANG NÓI', style: TextStyle(color: liveColor, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 1)),
            ]),
            const SizedBox(height: 6),
            Text(
              translated.isEmpty ? '…' : translated,
              style: TextStyle(fontSize: fontSize, height: 1.35, fontWeight: FontWeight.w600, color: translated.isEmpty ? p.textDim : null),
            ),
            if (showOriginal) ...[
              const SizedBox(height: 4),
              Text(original, style: TextStyle(fontSize: fontSize * 0.72, color: p.textDim, height: 1.3)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Chat-style bubble: the other side on the left, me on the right.
class _Bubble extends StatelessWidget {
  const _Bubble(this.line, this.fontSize, this.showOriginal, {this.mode = Mode.faceToFace, this.onRename});
  final void Function(Line)? onRename;
  final Line line;
  final double fontSize;
  final bool showOriginal;
  final Mode mode;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = Palette.of(context);
    final isOcr = line.source == 'chat';
    final isLecture = mode == Mode.study && line.source == 'sys';
    final mine = line.source == 'mic' && !isLecture && line.speakerLabel == null;
    final named = line.speakerLabel != null && !isOcr;
    final color = isOcr
        ? ocrColor
        : named
            ? speakerColors[(line.speaker - 1) % speakerColors.length]
            : (mine ? meColor : partnerColor);
    final label = isOcr
        ? 'Văn bản màn hình (OCR)'
        : (line.speakerLabel ?? (isLecture ? 'Bài giảng' : (sources[line.source]?.label ?? 'Đối tác')));
    // main text is always Vietnamese: the translation of the other side, or what I said
    final main = mine ? line.original : line.translated;
    final sub = mine ? line.translated : line.original;

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: Container(
          margin: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(
            color: p.panel,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: p.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(width: 4, color: color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 11, 18, 13),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      if (isOcr) ...[Icon(Icons.crop_free, size: 13, color: color), const SizedBox(width: 4)],
                      InkWell(
                        onTap: named && onRename != null ? () => onRename!(line) : null,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(label.toUpperCase(), style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.8)),
                          if (named) Icon(Icons.edit_outlined, size: 11, color: color),
                        ]),
                      ),
                      const SizedBox(width: 10),
                      Text(stamp(line.seconds), style: TextStyle(color: p.textDim, fontSize: 11.5)),
                      if (line.refined) ...[
                        const SizedBox(width: 8),
                        Tooltip(message: 'Gemini đã sửa lỗi nhận diện và làm rõ bản dịch', child: Icon(Icons.auto_awesome, size: 13, color: cs.primary)),
                      ],
                    ]),
                    const SizedBox(height: 5),
                    main == null
                        ? Text('Đang dịch…', style: TextStyle(fontSize: fontSize, color: p.textDim, fontStyle: FontStyle.italic))
                        : SelectableText(main, style: TextStyle(fontSize: fontSize, height: 1.35, fontWeight: FontWeight.w600)),
                    if (showOriginal && sub != null) ...[
                      const SizedBox(height: 5),
                      SelectableText(sub, style: TextStyle(fontSize: fontSize * 0.72, color: p.textDim, height: 1.3)),
                    ],
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
