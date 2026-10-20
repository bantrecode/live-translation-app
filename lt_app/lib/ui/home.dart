import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import '../core/engine.dart';
import '../core/services.dart';
import 'live_page.dart';
import 'mini_subtitle.dart';
import 'records_page.dart';
import 'settings_page.dart';

/// App shell: navigation (rail on wide windows, bottom bar on narrow ones) and the compact subtitle mode.
class Home extends StatefulWidget {
  const Home({super.key, required this.settings, required this.engine});
  final Settings settings;
  final Engine engine;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WindowListener {
  var _tab = 0;
  var _mini = false;
  Rect? _mainRect; // main window position/size, restored when leaving the subtitle window

  // On exit, stop the offline helper processes (translator, llama-server) so they do not keep
  // holding RAM after the window is closed.
  late final _lifecycle = AppLifecycleListener(onExitRequested: () async {
    widget.engine.dispose();
    return AppExitResponse.exit;
  });

  @override
  void initState() {
    super.initState();
    _lifecycle; // create the listener
    if (Platform.isWindows) windowManager.addListener(this);
  }

  @override
  void dispose() {
    if (Platform.isWindows) windowManager.removeListener(this);
    _lifecycle.dispose();
    super.dispose();
  }

  // remember where the user put the subtitle window
  @override
  void onWindowMoved() => _saveMini();

  @override
  void onWindowResized() => _saveMini();

  Future<void> _saveMini() async {
    if (!_mini) return;
    final r = await windowManager.getBounds();
    await widget.settings.set('miniRect', '${r.left},${r.top},${r.width},${r.height}');
  }

  /// True if the centre of [r] is on one of the connected screens (a saved spot may belong to a monitor
  /// that is no longer attached).
  Future<bool> _onScreen(Rect r) async {
    for (final d in await screenRetriever.getAllDisplays()) {
      final p = d.visiblePosition ?? Offset.zero;
      final s = d.visibleSize ?? d.size;
      if (Rect.fromLTWH(p.dx, p.dy, s.width, s.height).contains(r.center)) return true;
    }
    return false;
  }

  Future<void> _setMini(bool on) async {
    if (Platform.isWindows && on) _mainRect = await windowManager.getBounds();
    setState(() => _mini = on);
    if (!Platform.isWindows) return;
    await windowManager.setAlwaysOnTop(on);
    await windowManager.setOpacity(on ? widget.settings.subOpacity : 1);
    if (on) {
      final saved = widget.settings.miniRect;
      final usable = saved != null && await _onScreen(saved);
      await windowManager.setSize(usable ? saved.size : const Size(900, 190));
      if (usable) await windowManager.setPosition(saved.topLeft);
    } else {
      final main = _mainRect;
      await windowManager.setSize(main?.size ?? const Size(1100, 760));
      if (main != null) await windowManager.setPosition(main.topLeft);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_mini) {
      return MiniSubtitle(
        engine: widget.engine,
        settings: widget.settings,
        onExit: () => _setMini(false),
      );
    }
    final pages = [
      LivePage(settings: widget.settings, engine: widget.engine, onMini: () => _setMini(true)),
      RecordsPage(settings: widget.settings, engine: widget.engine),
      SettingsPage(settings: widget.settings, engine: widget.engine),
    ];
    const items = [
      (Icons.mic_none, Icons.mic, 'Trực tiếp'),
      (Icons.history, Icons.history, 'Bản ghi'),
      (Icons.settings_outlined, Icons.settings, 'Cài đặt'),
    ];
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 720;
      if (wide) {
        return Scaffold(
          body: Row(children: [
            NavigationRail(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              labelType: NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Icon(Icons.translate, size: 32, color: Theme.of(context).colorScheme.primary),
              ),
              destinations: [
                for (final i in items)
                  NavigationRailDestination(icon: Icon(i.$1), selectedIcon: Icon(i.$2), label: Text(i.$3)),
              ],
            ),
            Expanded(child: SafeArea(child: pages[_tab])),
          ]),
        );
      }
      return Scaffold(
        body: SafeArea(child: pages[_tab]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            for (final i in items) NavigationDestination(icon: Icon(i.$1), selectedIcon: Icon(i.$2), label: i.$3),
          ],
        ),
      );
    });
  }
}
