import 'dart:io';

import 'package:archive/archive_io.dart';

import 'export.dart' show parseTranscript;

/// Pure file-level helpers for the records library: search, backup, per-folder glossary and
/// merging a folder into one document. No UI here, so each piece is testable on a temp directory.

bool isRecordFile(File f) {
  final n = f.uri.pathSegments.last;
  return n.endsWith('.txt') && !n.startsWith('hotwords');
}

String _lower(String s) => s.toLowerCase();

/// Letters without accents, so "ban ghi" finds "bản ghi" and "vlan" finds "VLAN".
String fold(String s) {
  const from = 'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ';
  const to = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
  final b = StringBuffer();
  for (final r in _lower(s).runes) {
    final c = String.fromCharCode(r);
    final i = from.indexOf(c);
    b.write(i >= 0 ? to[i] : c);
  }
  return b.toString();
}

class SearchHit {
  SearchHit(this.file, this.folder, this.snippet, this.count);
  final File file;
  final String folder; // '' = main list
  final String snippet; // the first matching line
  final int count; // matching lines in this record
}

/// Looks in every record under [root] (main list and one level of folders). All words must appear in the
/// same record (any order); the file name counts too. Newest records first.
List<SearchHit> searchRecords(Directory root, String query) {
  final words = fold(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty || !root.existsSync()) return [];
  final hits = <SearchHit>[];
  void scan(Directory d, String folder) {
    for (final f in d.listSync().whereType<File>().where(isRecordFile)) {
      String text;
      try {
        text = f.readAsStringSync();
      } catch (_) {
        continue;
      }
      final all = fold('${f.uri.pathSegments.last}\n$text');
      if (!words.every(all.contains)) continue;
      final lines = text.split('\n');
      final matching = lines.where((l) {
        final fl = fold(l);
        return words.any(fl.contains);
      }).toList();
      final best = lines.firstWhere((l) {
        final fl = fold(l);
        return words.every(fl.contains);
      }, orElse: () => matching.isEmpty ? '' : matching.first);
      hits.add(SearchHit(f, folder, best.trim(), matching.length));
    }
  }

  scan(root, '');
  for (final d in root.listSync().whereType<Directory>()) {
    scan(d, d.uri.pathSegments.where((x) => x.isNotEmpty).last);
  }
  hits.sort((a, b) => b.file.uri.pathSegments.last.compareTo(a.file.uri.pathSegments.last));
  return hits;
}

/// Zips the whole records directory (records, summaries, exports, glossaries) into [out].
/// Returns the number of files stored.
Future<int> backupRecords(Directory root, File out) async {
  final enc = ZipFileEncoder()..create(out.path);
  var n = 0;
  for (final e in root.listSync(recursive: true).whereType<File>()) {
    final rel = e.path.substring(root.path.length).replaceAll(r'\', '/').replaceFirst(RegExp(r'^/'), '');
    await enc.addFile(e, rel);
    n++;
  }
  await enc.close();
  return n;
}

/// Brings a backup back: extracts into [root], never overwriting a record that already exists.
/// Returns how many files were added.
Future<int> restoreRecords(File zip, Directory root) async {
  final archive = ZipDecoder().decodeBytes(zip.readAsBytesSync());
  var n = 0;
  for (final f in archive.files.where((f) => f.isFile)) {
    final rel = f.name.replaceAll(r'\', '/');
    if (rel.startsWith('/') || rel.split('/').contains('..')) continue; // refuse paths that leave the folder
    final dest = File('${root.path}/$rel');
    if (dest.existsSync()) continue;
    dest.parent.createSync(recursive: true);
    dest.writeAsBytesSync(f.content as List<int>);
    n++;
  }
  return n;
}

/// Glossary of one folder: spellings that apply only to recordings made in it (same `wrong=right` lines as
/// the global glossary).
File folderGlossaryFile(Directory root, String folder) => File('${root.path}/$folder/terms.glossary');

String readFolderGlossary(Directory root, String folder) {
  if (folder.isEmpty) return '';
  final f = folderGlossaryFile(root, folder);
  return f.existsSync() ? f.readAsStringSync() : '';
}

/// Global glossary first, then the folder's; for the same word the folder's line wins because it is applied last.
String combineGlossary(String global, String folder) => [global.trim(), folder.trim()].where((s) => s.isNotEmpty).join('\n');

/// All records of a folder as one transcript, oldest first, each preceded by its title so the summary
/// can tell the sessions apart.
String mergeFolder(Directory dir) {
  final files = dir.listSync().whereType<File>().where(isRecordFile).toList()..sort((a, b) => a.path.compareTo(b.path));
  final b = StringBuffer();
  for (final f in files) {
    final text = f.readAsStringSync().trim();
    if (parseTranscript(text).isEmpty) continue;
    b.writeln('=== Buổi ${f.uri.pathSegments.last.replaceAll('.txt', '')} ===');
    b.writeln(text);
    b.writeln();
  }
  return b.toString().trim();
}
