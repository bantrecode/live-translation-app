import 'dart:io';

import 'package:flutter/material.dart';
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

class _HomeState extends State<Home> {
  var _tab = 0;
  var _mini = false;

  Future<void> _setMini(bool on) async {
    setState(() => _mini = on);
    if (!Platform.isWindows) return;
    await windowManager.setAlwaysOnTop(on);
    await windowManager.setOpacity(on ? 0.9 : 1);
    await windowManager.setSize(on ? const Size(900, 190) : const Size(1100, 760));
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
      SettingsPage(settings: widget.settings),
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
