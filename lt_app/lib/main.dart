import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'core/engine.dart';
import 'core/services.dart';
import 'ui/home.dart';
import 'ui/theme.dart';

bool get isDesktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (isDesktop) {
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(size: Size(1100, 760), minimumSize: Size(420, 140), title: 'Live Translation'),
      () async {
        await windowManager.show();
        await windowManager.focus();
      },
    );
  }
  final settings = await Settings.load();
  final engine = Engine(settings);
  await engine.init();
  runApp(App(settings: settings, engine: engine));
}

class App extends StatelessWidget {
  const App({super.key, required this.settings, required this.engine});
  final Settings settings;
  final Engine engine;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Live Translation',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        home: Home(settings: settings, engine: engine),
      );
}
