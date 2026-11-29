import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:window_manager/window_manager.dart';

import 'core/engine/engine.dart';
import 'core/data/services.dart';
import 'ui/shell/home.dart';
import 'ui/theme/theme.dart';

bool get isDesktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

Future<void> main() async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      debugPrint('Flutter Error: ${details.exceptionAsString()}');
    };

    if (isDesktop) {
      try {
        await windowManager.ensureInitialized();
        await windowManager.waitUntilReadyToShow(
          const WindowOptions(size: Size(1100, 760), minimumSize: Size(420, 140), title: 'Live Translation'),
          () async {
            await windowManager.show();
            await windowManager.focus();
          },
        );
      } catch (e) {
        debugPrint('WindowManager init warning: $e');
      }
    }

    // Auto-request microphone permission on mobile devices
    if (!isDesktop) {
      try {
        unawaited(Permission.microphone.request());
      } catch (e) {
        debugPrint('Microphone permission request error: $e');
      }
    }

    final settings = await Settings.load();
    final engine = Engine(settings);

    try {
      await engine.init();
    } catch (e) {
      debugPrint('Engine init warning: $e');
    }

    runApp(App(settings: settings, engine: engine));
  }, (error, stack) {
    debugPrint('Uncaught async error: $error\n$stack');
  });
}

class App extends StatelessWidget {
  const App({super.key, required this.settings, required this.engine});
  final Settings settings;
  final Engine engine;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: settings,
        builder: (_, _) => MaterialApp(
          title: 'Live Translation',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: settings.darkMode ? ThemeMode.dark : ThemeMode.light,
          home: Home(settings: settings, engine: engine),
        ),
      );
}
