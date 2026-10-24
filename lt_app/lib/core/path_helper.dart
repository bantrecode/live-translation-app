import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Folders searched for models & offline tools:
/// 1. `models/` next to the running executable (shipped with the installer/portable package).
/// 2. `Directory.current/models` (working directory when launched from CLI or IDE).
/// 3. The per-user application support folder.
Future<List<String>> modelRoots() async {
  final roots = <String>[];

  // 1. Next to the resolved executable
  try {
    final exeDir = File(Platform.resolvedExecutable).parent.path.replaceAll(r'\', '/');
    roots.add('$exeDir/models');
  } catch (_) {}

  // 2. Relative to Directory.current
  try {
    final curDir = Directory.current.path.replaceAll(r'\', '/');
    final curModels = '$curDir/models';
    if (!roots.contains(curModels)) roots.add(curModels);
  } catch (_) {}

  // 3. User support directory
  try {
    final appSupport = (await getApplicationSupportDirectory()).path.replaceAll(r'\', '/');
    final supportModels = '$appSupport/models';
    if (!roots.contains(supportModels)) roots.add(supportModels);
  } catch (_) {}

  return roots;
}

