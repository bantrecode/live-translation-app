import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/engine.dart';
import '../core/services.dart';
import 'theme.dart';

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

  @override
  void initState() {
    super.initState();
    e.addListener(_onEngine);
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
    setState(() => _font = v.clamp(14, 34));
    widget.settings.set('fontSize', _font);
  }

  String get _clock {
    final s = e.elapsed.toInt();
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDesktop = Platform.isWindows;
    final running = e.state == EngineState.running;
    final loading = e.state == EngineState.loading;
    return Column(children: [
      _header(context, running, loading),
      if (e.micWarning.isNotEmpty)
        _banner(e.micWarning, Colors.orange, Icons.mic_off),
      if (isDesktop && _mode == Mode.meeting && !widget.settings.headphones)
        _banner(
            'Họp online: nên đeo tai nghe. Nếu dùng loa ngoài, app sẽ bỏ qua micro khi loa đang phát '
            '(vào Cài đặt → bật "đang đeo tai nghe" nếu bạn dùng tai nghe).',
            Colors.amber,
            Icons.headphones),
      if (isDesktop && _mode == Mode.faceToFace)
        _banner(
            'Gặp mặt: đặt laptop giữa hai người, cách mỗi người khoảng 0,5–1 m, nơi yên tĩnh. '
            'App nghe cả hai: tiếng Anh của người đối diện (dịch sang Việt) và tiếng Việt của bạn (dịch sang Anh), tự nhận ra ngôn ngữ từng câu.',
            Colors.blue,
            Icons.people_alt_outlined),
      if (!isDesktop && _mode == Mode.faceToFace && (!_hideFaceNotice || _showNoticeManual))
        _banner(
            'Hội thoại 2 chiều: Đặt điện thoại giữa hai người (cách 0,5–1 m). '
            'App tự động nhận diện tiếng Anh và tiếng Việt qua Micro để dịch trực tiếp.',
            Colors.blue,
            Icons.phone_android,
            onClose: () {
              setState(() {
                _hideFaceNotice = true;
                _showNoticeManual = false;
              });
              widget.settings.hideFaceNotice = true;
            }),
      if (!isDesktop && _mode == Mode.study && (!_hideStudyNotice || _showNoticeManual))
        _banner(
            'Lưu ý: Ứng dụng thu âm bài giảng trực tiếp qua Micro điện thoại. '
            'Android không hỗ trợ thu âm thanh nội bộ từ app khác (YouTube, Zoom...) do chính sách bảo mật của hệ điều hành.',
            Colors.amber,
            Icons.info_outline,
            onClose: () {
              setState(() {
                _hideStudyNotice = true;
                _showNoticeManual = false;
              });
              widget.settings.hideStudyNotice = true;
            }),
      Expanded(
        child: Stack(children: [
          e.lines.isEmpty
              ? _empty(context, running, loading)
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: e.lines.length,
                  itemBuilder: (_, i) => _Bubble(e.lines[i], _font, _showOriginal, mode: _mode),
                ),
          if (!_follow && e.lines.isNotEmpty)
            Positioned(
              right: 24,
              bottom: 12,
              child: FloatingActionButton.small(
                onPressed: () {
                  setState(() => _follow = true);
                  _scroll.jumpTo(_scroll.position.maxScrollExtent);
                },
                child: const Icon(Icons.keyboard_double_arrow_down),
              ),
            ),
        ]),
      ),
      _controls(context, running, loading, cs),
    ]);
  }

  Widget _banner(String text, Color color, IconData icon, {VoidCallback? onClose}) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.3))),
          if (onClose != null) ...[
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onClose,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(Icons.close, size: 16, color: color),
              ),
            ),
          ],
        ]),
      );

  Widget _header(BuildContext context, bool running, bool loading) {
    final cs = Theme.of(context).colorScheme;
    final isDesktop = Platform.isWindows;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SegmentedButton<Mode>(
            showSelectedIcon: false,
            segments: isDesktop
                ? const [
                    ButtonSegment(value: Mode.study, icon: Icon(Icons.school_outlined), label: Text('Học')),
                    ButtonSegment(value: Mode.meeting, icon: Icon(Icons.groups_outlined), label: Text('Họp online')),
                    ButtonSegment(value: Mode.faceToFace, icon: Icon(Icons.people_alt_outlined), label: Text('Gặp mặt')),
                  ]
                : const [
                    ButtonSegment(value: Mode.faceToFace, icon: Icon(Icons.people_alt_outlined), label: Text('Gặp mặt 2 chiều')),
                    ButtonSegment(value: Mode.study, icon: Icon(Icons.mic_external_on_outlined), label: Text('Nghe giảng (Micro)')),
                  ],
            selected: {_mode},
            onSelectionChanged: (running || loading)
                ? null
                : (s) {
                    setState(() => _mode = s.first);
                    widget.settings.set('mode', s.first.name);
                  },
          ),
          Tooltip(
            message: isDesktop
                ? switch (_mode) {
                    Mode.study => 'Học: nghe âm thanh bài giảng/video từ loa máy tính (Zoom, Teams, YouTube)',
                    Mode.meeting => 'Họp online: nghe âm thanh hội thoại loa và micro của bạn',
                    Mode.faceToFace => 'Gặp mặt: đặt laptop giữa hai người, tự nhận diện tiếng Anh/Việt',
                  }
                : switch (_mode) {
                    Mode.faceToFace => 'Bấm để hiện/ẩn lưu ý: đặt điện thoại giữa hai người, tự nhận diện Anh/Việt để dịch hai chiều',
                    Mode.study => 'Bấm để hiện/ẩn lưu ý: thu tiếng Anh từ giảng viên/người nói qua Micro điện thoại để dịch sang tiếng Việt',
                    Mode.meeting => 'Gặp mặt qua Micro điện thoại',
                  },
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                setState(() => _showNoticeManual = !_showNoticeManual);
              },
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(Icons.info_outline, size: 20, color: _showNoticeManual ? cs.primary : cs.outline),
              ),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: e.network.online,
            builder: (_, online, _) {
              final offline = widget.settings.offlineMode || !online;
              return Tooltip(
                message: widget.settings.offlineMode
                    ? 'Chế độ offline: chỉ dùng mô hình trên máy'
                    : online
                        ? 'Có mạng: dịch bằng Google, tinh chỉnh bằng Gemini'
                        : 'Không có mạng: tự dùng mô hình ngoại tuyến (Google ML Kit / envit5)',
                child: Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(offline ? Icons.cloud_off : Icons.cloud_done_outlined, size: 16),
                  label: Text(offline ? 'Offline' : 'Trực tuyến'),
                ),
              );
            },
          ),
          if (running)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.fiber_manual_record, size: 12, color: Colors.red),
                const SizedBox(width: 6),
                Text('Đang nghe  $_clock', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
              ]),
            ),
          if (widget.isOcrActive)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.amber.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.crop_free, size: 12, color: Colors.deepOrange),
                SizedBox(width: 6),
                Text('Đang quét OCR', style: TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.w600, fontSize: 12)),
              ]),
            ),
          const SizedBox(width: 4),
          IconButton(tooltip: 'Giảm cỡ chữ', icon: const Icon(Icons.text_decrease), onPressed: () => _setFont(_font - 2)),
          IconButton(tooltip: 'Tăng cỡ chữ', icon: const Icon(Icons.text_increase), onPressed: () => _setFont(_font + 2)),
          IconButton(
            tooltip: _showOriginal ? 'Ẩn bản gốc' : 'Hiện bản gốc',
            isSelected: _showOriginal,
            icon: const Icon(Icons.subtitles_off_outlined),
            selectedIcon: const Icon(Icons.subtitles_outlined),
            onPressed: () {
              setState(() => _showOriginal = !_showOriginal);
              widget.settings.set('showOriginal', _showOriginal);
            },
          ),
          if (isDesktop) ...[
            IconButton.filledTonal(
              tooltip: 'Phụ đề nổi trên Zoom',
              icon: const Icon(Icons.picture_in_picture_alt_outlined),
              onPressed: widget.onMini,
            ),
            if (widget.onOcr != null)
              IconButton.filledTonal(
                tooltip: widget.isOcrActive
                    ? 'Đang mở khung OCR (Nhấn để đóng khung)'
                    : 'Dịch ô chat Teams/Zoom (Khung quét độc lập)',
                style: widget.isOcrActive
                    ? IconButton.styleFrom(
                        backgroundColor: cs.primary,
                        foregroundColor: cs.onPrimary,
                      )
                    : null,
                icon: Icon(widget.isOcrActive ? Icons.crop_free : Icons.crop_free_outlined),
                onPressed: widget.onOcr,
              ),
          ],
        ],
      ),
    );
  }

  Widget _empty(BuildContext context, bool running, bool loading) {
    final cs = Theme.of(context).colorScheme;
    final isDesktop = Platform.isWindows;
    if (running || loading) {
      final progress = e.downloadProgress;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (loading) ...[
              if (progress != null) ...[
                SizedBox(
                  width: 220,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: progress, minHeight: 8),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '${(progress * 100).toInt()}%',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: cs.primary,
                      ),
                ),
              ] else
                const CircularProgressIndicator(),
            ] else
              Icon(Icons.hearing, size: 48, color: cs.primary),
            const SizedBox(height: 16),
            Text(
              loading ? e.status : 'Đang nghe... bản dịch sẽ hiện ở đây',
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.outline, height: 1.4),
            ),
          ]),
        ),
      );
    }
    Widget step(IconData i, String t) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, size: 20, color: cs.primary),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: const TextStyle(fontSize: 13.5, height: 1.3))),
          ]),
        );
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480),
        margin: const EdgeInsets.symmetric(horizontal: 16),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Bắt đầu dịch', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              if (_mode == Mode.faceToFace) ...[
                step(isDesktop ? Icons.laptop_mac : Icons.phone_android, isDesktop ? 'Đặt laptop giữa hai người, cách mỗi người 0,5–1 m' : 'Đặt điện thoại giữa hai người, cách 0,5–1 m'),
                step(Icons.volume_off_outlined, 'Chọn nơi yên tĩnh, tắt nhạc và quạt gió nếu được'),
                step(Icons.translate, 'App tự động nghe hai chiều: Anh dịch sang Việt và Việt dịch sang Anh'),
              ] else ...[
                step(isDesktop ? Icons.headphones : Icons.mic, isDesktop ? 'Đeo tai nghe để micro không thu lại tiếng loa' : 'Đặt điện thoại gần người nói hoặc nguồn âm thanh'),
                step(isDesktop ? Icons.videocam_outlined : Icons.translate, isDesktop ? 'Mở bài giảng Zoom / Teams / YouTube' : 'Ứng dụng sẽ nhận diện giọng nói và dịch trực tiếp'),
              ],
              step(Icons.play_circle_outline, 'Bấm "Bắt đầu" bên dưới để dịch thời gian thực'),
              if (isDesktop)
                step(Icons.picture_in_picture_alt_outlined, 'Dùng phụ đề nổi để đọc ngay trên màn hình Zoom'),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _controls(BuildContext context, bool running, bool loading, ColorScheme cs) {
    final isDesktop = Platform.isWindows;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
      decoration: BoxDecoration(color: cs.surface, border: Border(top: BorderSide(color: cs.outlineVariant))),
      child: Row(children: [
        Expanded(
          child: Text(
            loading || !running
                ? e.status
                : e.paused
                    ? 'Đã tạm dừng'
                    : 'Nhận diện ~${e.lastRecognitionSeconds.toStringAsFixed(1)} giây/câu · ${e.lines.length} câu · '
                        'dịch: ${e.translateEngine == 'local' ? 'offline (envit5)' : 'Google'}'
                        '${e.refineNote.isEmpty ? '' : ' · ${e.refineNote}'}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.outline),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 12),
        if (running) ...[
          _Meters(engine: e, showSys: isDesktop && _mode != Mode.faceToFace, showMic: !isDesktop || _mode != Mode.study),
          const SizedBox(width: 12),
          IconButton.outlined(
            tooltip: e.paused ? 'Tiếp tục' : 'Tạm dừng',
            icon: Icon(e.paused ? Icons.play_arrow : Icons.pause),
            onPressed: e.togglePause,
          ),
          const SizedBox(width: 8),
        ],
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            style: running ? FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError) : null,
            onPressed: loading ? null : _toggle,
            icon: Icon(running ? Icons.stop_rounded : Icons.mic),
            label: Text(loading ? 'Chuẩn bị...' : running ? 'Dừng' : 'Bắt đầu', style: const TextStyle(fontSize: 16)),
          ),
        ),
      ]),
    );
  }
}

/// Two tiny level bars so the user can see that system audio (and the mic) are actually being heard.
class _Meters extends StatelessWidget {
  const _Meters({required this.engine, required this.showSys, required this.showMic});
  final Engine engine;
  final bool showSys, showMic;

  @override
  Widget build(BuildContext context) {
    Widget bar(String label, ValueNotifier<double> level, Color color) => Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: const TextStyle(fontSize: 11)),
          const SizedBox(width: 4),
          ValueListenableBuilder<double>(
            valueListenable: level,
            builder: (_, v, _) => ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                width: 56,
                height: 6,
                child: LinearProgressIndicator(value: v, color: color, backgroundColor: color.withValues(alpha: 0.15)),
              ),
            ),
          ),
        ]);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
      if (showSys) bar('Loa', engine.levels['sys']!, partnerColor),
      if (showMic) ...[if (showSys) const SizedBox(height: 4), bar('Mic', engine.levels['mic']!, meColor)],
    ]);
  }
}

/// Chat-style bubble: the other side on the left, me on the right.
class _Bubble extends StatelessWidget {
  const _Bubble(this.line, this.fontSize, this.showOriginal, {this.mode = Mode.faceToFace});
  final Line line;
  final double fontSize;
  final bool showOriginal;
  final Mode mode;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isOcr = line.source == 'chat';
    final isLecture = mode == Mode.study && line.source == 'sys';
    final mine = line.source == 'mic' && !isLecture;
    final color = isOcr ? const Color(0xFF0D9488) : (mine ? meColor : partnerColor);
    final label = isOcr
        ? 'Văn bản màn hình (OCR)'
        : (isLecture ? 'Bài giảng' : (sources[line.source]?.label ?? 'Đối tác'));
    // main text is always Vietnamese: the translation of the other side, or what I said
    final main = mine ? line.original : line.translated;
    final sub = mine ? line.translated : line.original;

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.09),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(mine ? 16 : 4),
              bottomRight: Radius.circular(mine ? 4 : 16),
            ),
            border: Border.all(color: color.withValues(alpha: 0.25)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (isOcr) ...[
                Icon(Icons.crop_free, size: 13, color: color),
                const SizedBox(width: 4),
              ],
              Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12)),
              const SizedBox(width: 8),
              Text(stamp(line.seconds), style: TextStyle(color: cs.outline, fontSize: 12)),
              if (line.refined) ...[
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Gemini đã sửa lỗi nhận diện và làm rõ bản dịch',
                  child: Icon(Icons.auto_awesome, size: 13, color: cs.primary),
                ),
              ],
            ]),
            const SizedBox(height: 4),
            main == null
                ? Text('Đang dịch...', style: TextStyle(fontSize: fontSize, color: cs.outline, fontStyle: FontStyle.italic))
                : SelectableText(main, style: TextStyle(fontSize: fontSize, height: 1.35, fontWeight: FontWeight.w500)),
            if (showOriginal && sub != null) ...[
              const SizedBox(height: 4),
              SelectableText(sub, style: TextStyle(fontSize: fontSize * 0.72, color: cs.outline, height: 1.3)),
            ],
          ]),
        ),
      ),
    );
  }
}
