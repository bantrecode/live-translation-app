import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Folders searched for models & offline tools:
/// 1. `models/` next to the running executable (shipped with the installer/portable package).
/// 2. `Directory.current/models` (working directory when launched from CLI or IDE).
/// 3. The per-user application support folder.
/// 4. An `offline_models` folder at the top of any drive.
Future<List<String>> modelRoots() async {
  final roots = <String>[];

  // Mobile (Android / iOS): strictly search in app-sandboxed directories
  // Never probe desktop executables (/system/bin) or desktop drive letters (C:/, D:/)
  if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
    try {
      final appSupport = (await getApplicationSupportDirectory()).path.replaceAll(r'\', '/');
      final supportModels = '$appSupport/models';
      if (!roots.contains(supportModels)) roots.add(supportModels);
    } catch (_) {}
    try {
      final appDocs = (await getApplicationDocumentsDirectory()).path.replaceAll(r'\', '/');
      final docModels = '$appDocs/models';
      if (!roots.contains(docModels)) roots.add(docModels);
    } catch (_) {}
    return roots;
  }

  // Desktop search paths:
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
    final curOffline = '$curDir/offline_models';
    if (!roots.contains(curOffline)) roots.add(curOffline);
  } catch (_) {}

  // 3. User support directory
  try {
    final appSupport = (await getApplicationSupportDirectory()).path.replaceAll(r'\', '/');
    final supportModels = '$appSupport/models';
    if (!roots.contains(supportModels)) roots.add(supportModels);
  } catch (_) {}

  // 4. An `offline_models` folder at the top of any drive (e.g. a USB stick or data disk carrying the models)
  if (Platform.isWindows) {
    for (var c = 'C'.codeUnitAt(0); c <= 'Z'.codeUnitAt(0); c++) {
      final p = '${String.fromCharCode(c)}:/offline_models';
      try {
        if (Directory(p).existsSync() && !roots.contains(p)) roots.add(p);
      } catch (_) {}
    }
  }

  return roots;
}

/// Primary directory where downloaded or user-provided models should reside.
Future<String> primaryModelDir() async {
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path.replaceAll(r'\', '/');
      final dir = Directory('$exeDir/models');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return dir.path;
    } catch (_) {}
  }

  try {
    final appSupport = (await getApplicationSupportDirectory()).path.replaceAll(r'\', '/');
    final dir = Directory('$appSupport/models');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir.path;
  } catch (_) {
    final appDocs = (await getApplicationDocumentsDirectory()).path.replaceAll(r'\', '/');
    final dir = Directory('$appDocs/models');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir.path;
  }
}

