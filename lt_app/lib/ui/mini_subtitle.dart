import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../core/engine.dart';
import '../core/services.dart';

/// Compact always-on-top window with the latest Vietnamese lines, to sit over Zoom.
/// Drag to move; the window is resizable.
class MiniSubtitle extends StatefulWidget {
  const MiniSubtitle({super.key, required this.engine, required this.settings, required this.onExit});
  final Engine engine;
  final Settings settings;
  final VoidCallback onExit;
  @override
  State<MiniSubtitle> createState() => _MiniSubtitleState();
}

class _MiniSubtitleState extends State<MiniSubtitle> {
  late var _font = widget.settings.fontSize + 4;

  @override
  void initState() {
    super.initState();
    widget.engine.addListener(_rebuild);
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.engine.removeListener(_rebuild);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.engine;
    final running = e.state == EngineState.running;
    final last = e.lines.reversed.take(3).toList().reversed.toList();
    final text = last.isEmpty
        ? (running ? 'Đang nghe...' : 'Bấm ▶ để bắt đầu')
        : last.map((l) {
            if (l.source == 'mic') return 'Tôi: ${l.original}';
            return l.translated ?? '...';
          }).join('\n');
    Widget btn(IconData i, String tip, VoidCallback f) =>
        IconButton(color: Colors.white70, tooltip: tip, icon: Icon(i, size: 22), onPressed: f, visualDensity: VisualDensity.compact);

    return Scaffold(
      backgroundColor: const Color(0xFF111111),
      body: DragToMoveArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 6, 8),
          child: Row(children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(text,
                    maxLines: 5,
                    overflow: TextOverflow.fade,
                    style: TextStyle(color: Colors.white, fontSize: _font, height: 1.3, fontWeight: FontWeight.w500)),
              ),
            ),
            Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              btn(running ? Icons.stop_circle_outlined : Icons.play_circle_outline, running ? 'Dừng' : 'Bắt đầu', () {
                running ? e.stop() : e.start(lectureMode: widget.settings.lectureMode);
              }),
              Row(mainAxisSize: MainAxisSize.min, children: [
                btn(Icons.text_decrease, 'Giảm cỡ chữ', () => setState(() => _font = (_font - 2).clamp(14, 48))),
                btn(Icons.text_increase, 'Tăng cỡ chữ', () => setState(() => _font = (_font + 2).clamp(14, 48))),
                btn(Icons.open_in_full, 'Mở cửa sổ chính', widget.onExit),
              ]),
            ]),
          ]),
        ),
      ),
    );
  }
}
