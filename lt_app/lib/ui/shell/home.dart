import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import 'package:package_info_plus/package_info_plus.dart';

import '../../core/engine/engine.dart';
import '../../core/system/updater.dart';
import '../../core/ocr/screen_ocr.dart';
import '../../core/data/services.dart';
import '../pages/live_page.dart';
import '../theme/theme.dart';
import '../overlay/mini_subtitle.dart';
import '../pages/records_page.dart';
import '../pages/guide_page.dart';
import '../pages/settings_page.dart';

/// App shell: navigation (rail on wide windows, bottom bar on narrow ones),
/// the compact subtitle mode, and the transparent OCR Chat overlay.
class Home extends StatefulWidget {
  const Home({super.key, required this.settings, required this.engine});
  final Settings settings;
  final Engine engine;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WindowListener {
  var _tab = 0;
  var _version = '';
  var _mini = false;
  var _ocrOverlay = false;
  ScreenOcrController? _ocrController;
  Rect? _mainRect; // main window position/size, restored when leaving floating modes

  // On exit, stop helper processes and OCR timer so they do not keep holding resources.
  late final _lifecycle = AppLifecycleListener(onExitRequested: () async {
    _ocrController?.hideTargetFrame();
    _ocrController?.dispose();
    widget.engine.dispose();
    return AppExitResponse.exit;
  });

  @override
  void initState() {
    super.initState();
    _lifecycle; // create the listener
    if (Platform.isWindows) windowManager.addListener(this);
    PackageInfo.fromPlatform().then((p) {
      if (mounted) setState(() => _version = p.version);
    }, onError: (Object _) {});
    _checkForUpdateQuietly();
  }

  /// At most every 12 hours, ask for a newer version in the background and say so only if there is one.
  /// Any failure (no internet, GitHub busy) is ignored: this must never bother the user.
  Future<void> _checkForUpdateQuietly() async {
    final s = widget.settings;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - s.lastUpdateCheck < const Duration(hours: 12).inMilliseconds) return;
    try {
      final current = (await PackageInfo.fromPlatform()).version;
      final info = await Updater(apiBase: Platform.environment['LT_UPDATE_API'] ?? 'https://api.github.com').check(current);
      s.set('lastUpdateCheck', now);
      if (info == null || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 12),
        content: Text('Có bản mới ${info.version}. Vào Cài đặt để cập nhật.'),
        action: SnackBarAction(label: 'Mở Cài đặt', onPressed: () => setState(() => _tab = 2)),
      ));
    } catch (_) {}
  }

  @override
  void dispose() {
    if (Platform.isWindows) windowManager.removeListener(this);
    _ocrController?.hideTargetFrame();
    _ocrController?.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  // remember where the user put the floating windows
  @override
  void onWindowMoved() => _saveFloatingBounds();

  @override
  void onWindowResized() => _saveFloatingBounds();

  Future<void> _saveFloatingBounds() async {
    if (_mini) {
      final r = await windowManager.getBounds();
      await widget.settings.set('miniRect', '${r.left},${r.top},${r.width},${r.height}');
    } else if (_ocrOverlay) {
      final r = await windowManager.getBounds();
      await widget.settings.set('ocrRect', '${r.left},${r.top},${r.width},${r.height}');
    }
  }

  /// True if the centre of [r] is on one of the connected screens.
  Future<bool> _onScreen(Rect r) async {
    for (final d in await screenRetriever.getAllDisplays()) {
      final p = d.visiblePosition ?? Offset.zero;
      final s = d.visibleSize ?? d.size;
      if (Rect.fromLTWH(p.dx, p.dy, s.width, s.height).contains(r.center)) return true;
    }
    return false;
  }

  Future<void> _setMini(bool on) async {
    if (Platform.isWindows && on && !_mini && !_ocrOverlay) {
      _mainRect = await windowManager.getBounds();
    }
    setState(() => _mini = on);
    if (!Platform.isWindows) return;
    await windowManager.setAlwaysOnTop(on);
    await windowManager.setOpacity(1.0);
    await windowManager.setBackgroundColor(on ? Colors.transparent : const Color(0xFFFFFFFF));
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

  Future<void> _setOcrOverlay(bool on) async {
    if (_ocrController == null) {
      _ocrController = ScreenOcrController(
        translator: widget.engine.router.translate,
        // the original appears the moment it is read; the translation fills in right after
        onOcrDetected: widget.engine.addChatLine,
        onOcrTranslated: widget.engine.setChatTranslation,
        // the engine saves the OCR session as its own record; ending it is the frame closing
        onSessionEnded: () => unawaited(widget.engine.endOcrSession()),
        writeLog: false,
      );
      // closing the frame with its own X must flip the sidebar / Live buttons too
      _ocrController!.addListener(() {
        if (!Platform.isWindows || !mounted) return;
        final active = _ocrController!.isTargetFrameActive;
        if (active != _ocrOverlay) setState(() => _ocrOverlay = active);
      });
    }

    if (Platform.isWindows) {
      if (on) {
        await _ocrController!.showTargetFrame();
      } else {
        await _ocrController!.hideTargetFrame();
      }
    }
    setState(() => _ocrOverlay = on);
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
      LivePage(
        settings: widget.settings,
        engine: widget.engine,
        onMini: () => _setMini(true),
        onOcr: () => _setOcrOverlay(!_ocrOverlay),
        isOcrActive: _ocrOverlay,
      ),
      RecordsPage(settings: widget.settings, engine: widget.engine),
      SettingsPage(settings: widget.settings, engine: widget.engine),
      GuidePage(onOpenSettings: () => setState(() => _tab = 2)),
    ];
    final items = [
      (Icons.mic_none, Icons.mic, 'Trực tiếp'),
      (Icons.history, Icons.history, 'Bản ghi'),
      (Icons.settings_outlined, Icons.settings, 'Cài đặt'),
      (Icons.help_outline, Icons.help, 'Hướng dẫn'),
    ];
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 720;
      if (wide) {
        return Scaffold(
          body: Row(children: [
            _Sidebar(
              tab: _tab,
              items: items,
              onSelect: (i) => setState(() => _tab = i),
              ocrActive: _ocrOverlay,
              onOcr: Platform.isWindows ? () => _setOcrOverlay(!_ocrOverlay) : null,
              settings: widget.settings,
              version: _version,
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

/// Left navigation: logo, pages, and quick tools (OCR frame, light/dark theme).
class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.tab,
    required this.items,
    required this.onSelect,
    required this.ocrActive,
    required this.onOcr,
    required this.settings,
    required this.version,
  });
  final String version;
  final int tab;
  final List<(IconData, IconData, String)> items;
  final ValueChanged<int> onSelect;
  final bool ocrActive;
  final VoidCallback? onOcr;
  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: 208,
      decoration: BoxDecoration(color: p.panel, border: Border(right: BorderSide(color: p.border))),
      padding: const EdgeInsets.fromLTRB(14, 22, 14, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(gradient: brandGradient, borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.translate_rounded, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text('Live\nTranslation', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, height: 1.15)),
          ),
        ]),
        const SizedBox(height: 28),
        for (var i = 0; i < items.length; i++) _navItem(context, i),
        const Spacer(),
        if (onOcr != null)
          _action(context, ocrActive ? Icons.crop_free : Icons.crop_free_outlined, ocrActive ? 'Đóng khung OCR' : 'Dịch ô chat (OCR)',
              onOcr!, active: ocrActive),
        _action(
          context,
          Theme.of(context).brightness == Brightness.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          Theme.of(context).brightness == Brightness.dark ? 'Giao diện sáng' : 'Giao diện tối',
          () => settings.set('darkMode', Theme.of(context).brightness != Brightness.dark),
        ),
        const SizedBox(height: 6),
        Text(version.isEmpty ? '' : 'v$version', textAlign: TextAlign.center, style: TextStyle(color: cs.outline, fontSize: 11)),
      ]),
    );
  }

  Widget _navItem(BuildContext context, int i) {
    final cs = Theme.of(context).colorScheme;
    final selected = tab == i;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? cs.primary.withValues(alpha: 0.16) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onSelect(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(children: [
              Icon(selected ? items[i].$2 : items[i].$1, size: 20, color: selected ? cs.primary : cs.outline),
              const SizedBox(width: 12),
              Text(items[i].$3,
                  style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected ? cs.primary : cs.onSurface)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _action(BuildContext context, IconData icon, String label, VoidCallback onTap, {bool active = false}) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            Icon(icon, size: 19, color: active ? cs.primary : cs.outline),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: TextStyle(fontSize: 13, color: active ? cs.primary : cs.outline))),
          ]),
        ),
      ),
    );
  }
}
