// ignore_for_file: avoid_print
// Starts a long-running child, ties it to this process, then exits abruptly. The child must die with us.
import 'dart:io';

import 'package:live_translation/core/system/kill_on_exit.dart';

Future<void> main(List<String> a) async {
  final p = await Process.start('ping', ['-t', '127.0.0.1']);
  print('child pid ${p.pid}');
  print('tied: ${KillOnExit.add(p.pid)}');
  File(a[0]).writeAsStringSync('${p.pid}');
  await Future<void>.delayed(const Duration(seconds: 1));
  exit(0); // abrupt exit, no cleanup code runs
}
