

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/engine/engine.dart';
import '../../core/data/services.dart';
import '../theme/subtitle_style.dart';

/// Compact always-on-top window with the latest Vietnamese lines, to sit over Zoom.
/// Colours, size, opacity and line count come from Settings (Cài đặt → Phụ đề nổi).
class MiniSubtitle extends StatefulWidget {
  const MiniSubtitle({super.key, required this.engine, required this.settings, required this.onExit});
  final Engine engine;
  final Settings settings;
  final VoidCallback onExit;
  @override
  State<MiniSubtitle> createState() => _MiniSubtitleState();
}

class _MiniSubtitleState extends State<MiniSubtitle> {
  Settings get s => widget.settings;

  @override
  void initState() {
    super.initState();
    widget.engine.addListener(_rebuild);
    s.addListener(_onSettings);
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  void _onSettings() {
    // Opacity is applied to the background colour (per-pixel alpha), not the whole
    _rebuild();
  }

  @override
  void dispose() {
    widget.engine.removeListener(_rebuild);
    s.removeListener(_onSettings);
    super.dispose();
  }

  void _nextPreset() {
    final i = subtitlePresets.indexWhere((p) => p.text == s.subTextColor && p.bg == s.subBgColor);
    final p = subtitlePresets[(i + 1) % subtitlePresets.length];
    s.set('subTextColor', p.text);
    s.set('subBgColor', p.bg);
  }

  void _resize(double d) => s.set('subFont', (s.subFont + d).clamp(16.0, 64.0));

  @override
  Widget build(BuildContext context) {
    final e = widget.engine;
    final running = e.state == EngineState.running;
    final fg = Color(s.subTextColor);
    final isLight = fg.computeLuminance() > 0.5;
    final textShadows = [Shadow(color: isLight ? const Color(0xDD000000) : const Color(0xCCFFFFFF), offset: const Offset(1, 1), blurRadius: 2.5)];
    final dim = fg.withValues(alpha: 0.6);
    final weight = s.subBold ? FontWeight.w600 : FontWeight.w400;
    final last = e.lines.length <= s.subLines ? e.lines : e.lines.sublist(e.lines.length - s.subLines);

    final children = <Widget>[];
    for (final l in last) {
      if (l.source == 'mic') {
        children.add(Text('Tôi: ${l.original}', style: TextStyle(color: dim, fontSize: s.subFont * 0.85, fontWeight: weight, height: 1.3, shadows: textShadows)));
        continue;
      }
      final translated = l.translated;
      children.add(Text(
        translated ?? l.original, // show the English straight away while the translation is on its way
        style: TextStyle(
          color: translated == null ? dim : fg,
          fontSize: s.subFont,
          fontWeight: weight,
          fontStyle: translated == null ? FontStyle.italic : FontStyle.normal,
          height: 1.3,
        ),
      ));
      if (s.subShowEnglish && translated != null) {
        children.add(Text(l.original, style: TextStyle(color: dim, fontSize: s.subFont * 0.6, height: 1.25)));
      }
    }
    if (children.isEmpty) {
      children.add(Text(running ? 'Đang nghe...' : 'Bấm ▶ để bắt đầu',
          style: TextStyle(color: dim, fontSize: s.subFont, fontWeight: weight)));
    }

    Widget btn(IconData i, String tip, VoidCallback f) =>
        IconButton(color: dim, tooltip: tip, icon: Icon(i, size: 20), onPressed: f, visualDensity: VisualDensity.compact);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        decoration: BoxDecoration(
          color: Color(s.subBgColor).withValues(alpha: s.subOpacity),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: fg.withValues(alpha: 0.25), width: 1.2),
        ),
        child: DragToMoveArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 6, 8),
          child: Row(children: [
            Expanded(
              child: ClipRect(
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: children),
                ),
              ),
            ),
            Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                btn(running ? Icons.stop_circle_outlined : Icons.play_circle_outline, running ? 'Dừng' : 'Bắt đầu', () {
                  running ? e.stop() : e.start(mode: s.mode);
                }),
                if (running) btn(e.paused ? Icons.play_arrow : Icons.pause, e.paused ? 'Tiếp tục' : 'Tạm dừng', e.togglePause),
              ]),
              Row(mainAxisSize: MainAxisSize.min, children: [
                btn(Icons.palette_outlined, 'Đổi màu (bộ màu kế tiếp)', _nextPreset),
                btn(Icons.text_decrease, 'Giảm cỡ chữ', () => _resize(-2)),
                btn(Icons.text_increase, 'Tăng cỡ chữ', () => _resize(2)),
                btn(Icons.open_in_full, 'Mở cửa sổ chính', widget.onExit),
              ]),
            ]),
          ]),
        ),
      ),
      ),
    );
  }
}
