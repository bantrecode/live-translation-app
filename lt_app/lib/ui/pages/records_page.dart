import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/ai/ai_router.dart';
import '../../core/ai/study.dart';
import '../../core/engine/engine.dart';
import '../../core/data/export.dart';
import '../../core/data/library.dart';
import '../../core/data/services.dart';
import '../theme/theme.dart';
import '../widgets/markdown_view.dart';

/// Saved transcripts, with AI summary kept next to each file as `<name>.summary.md`. Records can be grouped
/// into folders (sub-folders of the records directory) such as one per customer or project.
class RecordsPage extends StatefulWidget {
  const RecordsPage({super.key, required this.settings, required this.engine});
  final Settings settings;
  final Engine engine;
  @override
  State<RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends State<RecordsPage> {
  var _files = <File>[];
  var _folders = <Directory>[];
  Directory? _root;
  Directory? _dir; // folder being browsed (the root, or one sub-folder)
  File? _selected;
  var _transcript = '';
  var _summary = '';
  final _study = <StudyKind, String>{}; // study material of the open record
  StudyKind? _studyBusy; // kind being generated right now
  var _busy = false;
  final _search = TextEditingController();
  var _hits = <SearchHit>[];

  String? _seenSaved;

  /// On a phone the list and the open record share one screen: opening the newest record automatically would hide the
  /// list, so there the user always starts from the list and taps a record.
  bool get _narrow {
    final v = WidgetsBinding.instance.platformDispatcher.views.first;
    return v.physicalSize.width / v.devicePixelRatio < 800;
  }

  @override
  void initState() {
    super.initState();
    _seenSaved = widget.engine.lastSavedPath;
    _reload(select: _narrow ? null : widget.engine.lastSavedPath);
    widget.engine.addListener(_onEngine);
  }

  /// A recording finished (or was rewritten after refinement) while this page is open: show it.
  void _onEngine() {
    final saved = widget.engine.lastSavedPath;
    if (saved == _seenSaved) return;
    _seenSaved = saved;
    if (mounted) _reload(select: _narrow ? null : saved);
  }

  @override
  void dispose() {
    widget.engine.removeListener(_onEngine);
    _search.dispose();
    super.dispose();
  }

  void _runSearch(String q) {
    final root = _root;
    setState(() => _hits = root == null ? [] : searchRecords(root, q));
  }

  /// Opens a search result: jumps into its folder and selects the record.
  Future<void> _openHit(SearchHit h) async {
    _search.clear();
    _hits = [];
    _dir = h.file.parent;
    await _reload(select: h.file.path);
  }

  Future<void> _backup() async {
    final root = _root;
    if (root == null) return;
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final out = File('${root.parent.path}/LiveTranslation_backup_${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}.zip');
    final n = await backupRecords(root, out);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 10),
      content: Text('Đã sao lưu $n file: ${out.path}'),
      action: SnackBarAction(label: 'Mở thư mục', onPressed: () => _openFolder(out)),
    ));
  }

  Future<void> _restore() async {
    final root = _root;
    if (root == null) return;
    final ctrl = TextEditingController();
    final path = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Khôi phục từ file sao lưu'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Chép file .zip sao lưu vào máy này, rồi dán đường dẫn đầy đủ của nó vào đây. Bản ghi nào đã có sẽ được giữ nguyên, chỉ thêm bản còn thiếu.',
              style: TextStyle(fontSize: 13)),
          const SizedBox(height: 10),
          TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(hintText: r'C:\Users\...\LiveTranslation_backup_20260101_1000.zip')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim().replaceAll('"', '')), child: const Text('Khôi phục')),
        ],
      ),
    );
    if (path == null || path.isEmpty) return;
    String msg;
    try {
      final f = File(path);
      msg = f.existsSync() ? 'Đã khôi phục ${await restoreRecords(f, root)} file.' : 'Không thấy file: $path';
    } catch (e) {
      msg = 'File sao lưu không đọc được: $e';
    }
    await _reload();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Edit the spellings that apply only to recordings made in this folder.
  Future<void> _editFolderGlossary(Directory d) async {
    final ctrl = TextEditingController(text: readFolderGlossary(_root!, _name(d)));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Từ điển của "${_name(d)}"'),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Mỗi dòng một từ, dạng  sai=đúng  (ví dụ  dante control=Dante Controller). Chỉ áp dụng khi ghi âm vào thư mục này, cộng thêm từ điển chung trong Cài đặt.',
                style: TextStyle(fontSize: 13)),
            const SizedBox(height: 10),
            TextField(controller: ctrl, autofocus: true, minLines: 6, maxLines: 12, decoration: const InputDecoration(border: OutlineInputBorder())),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lưu')),
        ],
      ),
    );
    if (ok != true) return;
    final f = folderGlossaryFile(_root!, _name(d));
    if (ctrl.text.trim().isEmpty) {
      if (f.existsSync()) f.deleteSync();
    } else {
      f.writeAsStringSync(ctrl.text);
    }
  }

  /// One document for the whole folder: every session merged, summarised once, saved as `_Tong_hop.summary.md`.
  Future<void> _summarizeFolder(Directory d) async {
    final merged = mergeFolder(d);
    if (merged.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Thư mục chưa có bản ghi nào để tóm tắt.')));
      return;
    }
    final out = File('${d.path}/_Tong_hop.summary.md');
    setState(() => _busy = true);
    try {
      final r = await summarizeRouted(widget.settings, widget.engine.localAi, merged,
          online: widget.engine.network.online.value, full: widget.settings.summaryDetail == summaryFull);
      final text = '# Tổng hợp thư mục ${_name(d)}\n\n${r.value}\n\n— Tóm tắt bởi: ${r.by}';
      await out.writeAsString(text);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Tổng hợp: ${_name(d)}'),
          content: SizedBox(width: 640, child: SingleChildScrollView(child: MarkdownView(text))),
          actions: [
            TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: text)), child: const Text('Sao chép')),
            TextButton(onPressed: () => _openFolder(out), child: const Text('Mở thư mục')),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng')),
          ],
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openRoot() {
    if (_root != null) _openFolder(File('${_root!.path}/x'));
  }

  // Files kept next to a record. Summary and study files are named after the full file name (`x.txt.summary.md`),
  // exports after the name without `.txt` (`x.docx`). Moving, renaming and deleting must treat both kinds.
  static final _fullNameExtras = ['.summary.md', for (final k in StudyKind.values) k.fileSuffix, '.cards.tsv'];
  static const _baseNameExtras = ['.docx', '.md', '.srt'];

  /// Every existing side file of [f] with the path it should have once the record is at [newPath].
  List<(File, String)> _sideFiles(File f, String newPath) {
    final oldBase = f.path.substring(0, f.path.length - 4);
    final newBase = newPath.substring(0, newPath.length - 4);
    return [
      for (final e in _fullNameExtras)
        if (File('${f.path}$e').existsSync()) (File('${f.path}$e'), '$newPath$e'),
      for (final e in _baseNameExtras)
        if (File('$oldBase$e').existsSync()) (File('$oldBase$e'), '$newBase$e'),
    ];
  }

  static String _name(FileSystemEntity e) => e.uri.pathSegments.where((x) => x.isNotEmpty).last;

  bool get _inFolder => _root != null && _dir != null && _dir!.path != _root!.path;

  Future<void> _reload({String? select}) async {
    final root = await recordsDir();
    _root = root;
    var dir = _dir ?? root;
    if (!dir.existsSync()) dir = root;
    // a freshly saved record lives in the root: show it
    if (select != null && File(select).parent.path != dir.path) dir = File(select).parent;
    _dir = dir;
    bool isRecord(File f) => f.path.endsWith('.txt') && !_name(f).startsWith('hotwords');
    final files = dir.listSync().whereType<File>().where(isRecord).toList()..sort((a, b) => b.path.compareTo(a.path));
    final folders = dir.path == root.path
        ? (root.listSync().whereType<Directory>().toList()..sort((a, b) => _name(a).toLowerCase().compareTo(_name(b).toLowerCase())))
        : <Directory>[];
    if (!mounted) return;
    setState(() {
      _files = files;
      _folders = folders;
    });
    final pick = select != null
        ? files.where((f) => f.path == select).firstOrNull
        : (_selected != null && files.any((f) => f.path == _selected!.path) ? _selected : (_narrow ? null : files.firstOrNull));
    if (pick != null) {
      await _open(pick);
    } else if (mounted) {
      setState(() => _selected = null);
    }
  }

  int _countIn(Directory d) => d.listSync().whereType<File>().where((f) => f.path.endsWith('.txt')).length;

  String _safe(String name) => name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();

  Future<String?> _askName(String title, {String initial = '', String hint = ''}) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Lưu')),
        ],
      ),
    );
  }

  Future<Directory?> _createFolder() async {
    final name = _safe(await _askName('Thư mục mới', hint: 'Ví dụ: Netgear, Khách hàng ABC') ?? '');
    if (name.isEmpty || _root == null) return null;
    final d = Directory('${_root!.path}/$name')..createSync(recursive: true);
    await _reload();
    return d;
  }

  Future<void> _renameFolder(Directory d) async {
    final name = _safe(await _askName('Đổi tên thư mục', initial: _name(d)) ?? '');
    if (name.isEmpty || name == _name(d)) return;
    final target = '${d.parent.path}/$name';
    if (Directory(target).existsSync()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Đã có thư mục "$name"')));
      return;
    }
    d.renameSync(target);
    if (_dir?.path == d.path) _dir = Directory(target);
    _selected = null;
    await _reload();
  }

  /// Deleting a folder never deletes records: they are moved back to the main list first.
  Future<void> _deleteFolder(Directory d) async {
    final n = _countIn(d);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xoá thư mục?'),
        content: Text(n == 0
            ? 'Thư mục "${_name(d)}" đang trống.'
            : 'Thư mục "${_name(d)}" có $n bản ghi. Các bản ghi sẽ được đưa ra danh sách chung, không bị xoá.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xoá thư mục')),
        ],
      ),
    );
    if (ok != true || _root == null) return;
    for (final f in d.listSync().whereType<File>()) {
      // the folder's own glossary and merged summary belong to the folder, they are not records to keep
      if (_name(f) == 'terms.glossary' || _name(f) == '_Tong_hop.summary.md') {
        f.deleteSync();
      } else {
        _moveFile(f, _root!);
      }
    }
    if (d.listSync().isEmpty) d.deleteSync();
    if (_dir?.path == d.path) _dir = _root;
    _selected = null;
    await _reload();
  }

  /// Moves one file into [target], renaming it if the name is already taken there.
  String _moveFile(File f, Directory target) {
    var name = _name(f);
    if (File('${target.path}/$name').existsSync()) {
      final dot = name.lastIndexOf('.');
      name = '${name.substring(0, dot)}_${DateTime.now().millisecondsSinceEpoch % 100000}${name.substring(dot)}';
    }
    final dest = '${target.path}/$name';
    f.renameSync(dest);
    return dest;
  }

  /// Moves a record with its summary and exports into [target] (a folder, or the root).
  Future<void> _moveRecord(File f, Directory target) async {
    if (f.parent.path == target.path) return;
    final side = _sideFiles(f, '${target.path}/${_name(f)}');
    final newPath = _moveFile(f, target);
    // _moveFile may have renamed the record because the name was taken: recompute the targets from the real path
    final moved = _sideFiles(f, newPath);
    for (final (from, to) in moved.isEmpty ? side : moved) {
      from.renameSync(to);
    }
    if (mounted) {
      final label = target.path == _root?.path ? 'danh sách chung' : 'thư mục "${_name(target)}"';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Đã chuyển vào $label')));
    }
    _selected = null;
    await _reload();
  }

  Future<void> _chooseFolderFor(File f) async {
    if (_root == null) return;
    final all = _root!.listSync().whereType<Directory>().toList()..sort((a, b) => _name(a).toLowerCase().compareTo(_name(b).toLowerCase()));
    final choice = await showDialog<Object>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Chuyển bản ghi vào thư mục'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'new'),
            child: const Row(children: [Icon(Icons.create_new_folder_outlined, size: 20), SizedBox(width: 10), Text('Thư mục mới…')]),
          ),
          for (final d in all)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, d),
              child: Row(children: [const Icon(Icons.folder_outlined, size: 20), const SizedBox(width: 10), Expanded(child: Text(_name(d))), Text('${_countIn(d)}')]),
            ),
          if (_inFolder)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'root'),
              child: const Row(children: [Icon(Icons.undo, size: 20), SizedBox(width: 10), Text('Đưa ra danh sách chung')]),
            ),
        ],
      ),
    );
    if (choice == null) return;
    if (choice == 'new') {
      final d = await _createFolder();
      if (d != null) await _moveRecord(f, d);
    } else if (choice == 'root') {
      await _moveRecord(f, _root!);
    } else if (choice is Directory) {
      await _moveRecord(f, choice);
    }
  }

  File _summaryFile(File f) => File('${f.path}.summary.md');

  Future<void> _open(File f) async {
    final t = await f.readAsString();
    final sf = _summaryFile(f);
    final s = sf.existsSync() ? await sf.readAsString() : '';
    final study = <StudyKind, String>{
      for (final k in StudyKind.values)
        if (File('${f.path}${k.fileSuffix}').existsSync()) k: await File('${f.path}${k.fileSuffix}').readAsString(),
    };
    if (!mounted) return;
    setState(() {
      _selected = f;
      _transcript = t;
      _summary = s;
      _study
        ..clear()
        ..addAll(study);
    });
  }

  Future<void> _summarize() async {
    final f = _selected!;
    setState(() => _busy = true);
    try {
      final r = await summarizeRouted(widget.settings, widget.engine.localAi, _transcript,
          online: widget.engine.network.online.value, full: widget.settings.summaryDetail == summaryFull);
      final text = '${r.value}\n\n— Tóm tắt bởi: ${r.by}';
      await _summaryFile(f).writeAsString(text);
      if (mounted && _selected?.path == f.path) setState(() => _summary = text);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _makeStudy(StudyKind kind) async {
    final f = _selected!;
    setState(() => _studyBusy = kind);
    try {
      final r = await generateStudy(widget.settings, widget.engine.localAi, _transcript, kind, online: widget.engine.network.online.value);
      final text = '${r.value.trim()}\n\n— Tạo bởi: ${r.by}';
      await File('${f.path}${kind.fileSuffix}').writeAsString(text);
      if (mounted && _selected?.path == f.path) setState(() => _study[kind] = text);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _studyBusy = null);
    }
  }

  /// Saves the flashcards as a tab-separated file Anki can import (File > Import).
  Future<void> _exportAnki() async {
    final f = _selected!;
    final cards = parseFlashcards(_study[StudyKind.cards] ?? '');
    if (cards.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Chưa đọc được thẻ nào. Hãy tạo lại thẻ ôn tập.')));
      return;
    }
    final out = File('${f.path}.cards.tsv');
    await out.writeAsString(toAnkiTsv(cards));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Đã xuất ${cards.length} thẻ cho Anki: ${out.path}'),
      action: SnackBarAction(label: 'Mở thư mục', onPressed: () => _openFolder(out)),
    ));
  }

  /// Writes `<record>.docx`, `<record>.md` or `<record>.srt` next to the transcript.
  Future<void> _export(String kind) async {
    final f = _selected!;
    final entries = parseTranscript(_transcript);
    if (entries.isEmpty) return;
    final base = f.path.substring(0, f.path.length - 4); // strip .txt
    final summary = _summary.replaceAll(RegExp(r'\n+— Tóm tắt bởi: .*$'), '');
    final out = File(kind == 'docx' ? '$base.docx' : (kind == 'md' ? '$base.md' : '$base.srt'));
    if (kind == 'docx') {
      await out.writeAsBytes(toDocx(entries, title: _title(f), summary: summary));
    } else {
      await out.writeAsString(kind == 'md' ? toMarkdown(entries, title: _title(f), summary: summary) : toSrt(entries));
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Đã xuất: ${out.path}'),
      action: SnackBarAction(label: 'Mở thư mục', onPressed: () => _openFolder(out)),
    ));
  }

  Future<void> _rename(File f) async {
    final raw = f.uri.pathSegments.last;
    final currentBase = raw.endsWith('.txt') ? raw.substring(0, raw.length - 4) : raw;
    final ctrl = TextEditingController(text: currentBase);

    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đổi tên bản ghi'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Nhập tên mới dễ nhớ cho bản ghi này:'),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Tên bản ghi',
                hintText: 'Ví dụ: Họp Đối Tác ABC, Thảo Luận Dự Án...',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
            const SizedBox(height: 8),
            Text(
              'Tên file hiện tại: $raw',
              style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.outline),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Lưu tên'),
          ),
        ],
      ),
    );

    if (newName == null || newName.isEmpty) return;

    // Sanitize for file system
    final safeName = newName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    if (safeName.isEmpty) return;

    final dir = f.parent;
    final newTxt = File('${dir.path}/$safeName.txt');

    if (newTxt.path == f.path) return;

    if (newTxt.existsSync()) {
      if (!mounted) return;
      final overwrite = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Tên file đã tồn tại'),
          content: Text('Bản ghi "$safeName.txt" đã tồn tại. Bạn có muốn ghi đè không?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ghi đè')),
          ],
        ),
      );
      if (overwrite != true) return;
    }

    try {
      // the record first, then everything that belongs to it (summary, study material, exports)
      final side = _sideFiles(f, newTxt.path);
      f.renameSync(newTxt.path);
      for (final (from, to) in side) {
        from.renameSync(to);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đã đổi tên thành: $safeName')),
        );
      }
      await _reload(select: newTxt.path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi đổi tên: $e')),
        );
      }
    }
  }

  void _openFile(File f) {
    if (Platform.isWindows) {
      // Dùng explorer.exe trực tiếp, tránh gọi cmd.exe /c start để không bị CrowdStrike/EDR gắn cờ LOLBIN
      Process.run('explorer.exe', [f.path.replaceAll('/', '\\')]);
    }
  }

  void _openFolder(File f) {
    if (Platform.isWindows) {
      Process.run('explorer', ['/select,', f.path.replaceAll('/', '\\')]);
    }
  }

  Future<void> _delete() async {
    final f = _selected!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xoá bản ghi?'),
        content: Text('Bản ghi "${_title(f)}" và các file tóm tắt, xuất file đi kèm sẽ bị xoá vĩnh viễn.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xoá')),
        ],
      ),
    );
    if (ok != true) return;
    final side = _sideFiles(f, f.path);
    f.deleteSync();
    for (final (from, _) in side) {
      from.deleteSync();
    }
    _selected = null;
    await _reload();
  }

  String _title(File f) {
    final raw = f.uri.pathSegments.last;
    final name = raw.endsWith('.txt') ? raw.substring(0, raw.length - 4) : raw;
    final m = RegExp(r'^(meeting|ocr)_(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})$').firstMatch(name);
    if (m != null) {
      final when = '${m[4]}/${m[3]}/${m[2]}  ${m[5]}:${m[6]}';
      return m[1] == 'ocr' ? 'Quét màn hình (OCR)  $when' : when;
    }
    return name;
  }

  String _dateTimeSubtitle(File f) {
    final raw = f.uri.pathSegments.last;
    final name = raw.endsWith('.txt') ? raw.substring(0, raw.length - 4) : raw;
    final m = RegExp(r'(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})').firstMatch(name);
    if (m != null) {
      return '${m[3]}/${m[2]}/${m[1]} ${m[4]}:${m[5]}';
    }
    try {
      final dt = f.statSync().modified;
      String two(int n) => n.toString().padLeft(2, '0');
      return '${two(dt.day)}/${two(dt.month)}/${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_files.isEmpty && _folders.isEmpty && !_inFolder) {
      return Center(child: Text('Chưa có bản ghi nào. Dừng một phiên dịch để lưu.', style: TextStyle(color: cs.outline)));
    }
    return LayoutBuilder(builder: (context, c) {
      final list = ListView(
        padding: const EdgeInsets.all(12),
        children: [
          TextField(
            controller: _search,
            onChanged: _runSearch,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Tìm trong mọi bản ghi (ví dụ: VLAN, Dante Controller)',
              isDense: true,
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(icon: const Icon(Icons.close), onPressed: () { _search.clear(); _runSearch(''); }),
            ),
          ),
          const SizedBox(height: 10),
          if (_search.text.trim().isNotEmpty) ...[
            if (_hits.isEmpty)
              Padding(padding: const EdgeInsets.all(24), child: Text('Không thấy "${_search.text.trim()}" trong bản ghi nào.', style: TextStyle(color: cs.outline))),
            for (final h in _hits)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.search),
                  title: Text(_title(h.file), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${h.folder.isEmpty ? 'Chung' : h.folder} · ${h.count} dòng khớp\n${h.snippet}', maxLines: 3, overflow: TextOverflow.ellipsis),
                  isThreeLine: true,
                  onTap: () => _openHit(h),
                ),
              ),
          ] else ...[
          _folderBar(context),
          if (_inFolder && _files.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Thư mục trống. Dùng menu ⋮ của một bản ghi → "Chuyển vào thư mục…".', style: TextStyle(color: cs.outline)),
            ),
          for (final d in _folders) _folderTile(context, d),
          for (final f in _files)
            Card(
              color: f.path == _selected?.path ? cs.primaryContainer : null,
              child: ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(
                  _title(f),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        _dateTimeSubtitle(f),
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                      if (_summaryFile(f).existsSync()) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: Colors.green.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
                          ),
                          child: const Text('Đã tóm tắt', style: TextStyle(fontSize: 10, color: Colors.green, fontWeight: FontWeight.w500)),
                        ),
                      ],
                    ],
                  ),
                ),
                trailing: PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, size: 20),
                  tooltip: 'Thao tác file',
                  onSelected: (action) {
                    if (action == 'rename') _rename(f);
                    if (action == 'move') _chooseFolderFor(f);
                    if (action == 'open') _openFile(f);
                    if (action == 'folder') _openFolder(f);
                    if (action == 'delete') {
                      _selected = f;
                      _delete();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'rename',
                      child: Row(children: [Icon(Icons.drive_file_rename_outline, size: 18), SizedBox(width: 8), Text('Đổi tên')]),
                    ),
                    PopupMenuItem(
                      value: 'move',
                      child: Row(children: [Icon(Icons.drive_file_move_outlined, size: 18), SizedBox(width: 8), Text('Chuyển vào thư mục…')]),
                    ),
                    PopupMenuItem(
                      value: 'open',
                      child: Row(children: [Icon(Icons.open_in_new, size: 18), SizedBox(width: 8), Text('Mở file')]),
                    ),
                    PopupMenuItem(
                      value: 'folder',
                      child: Row(children: [Icon(Icons.folder_open, size: 18), SizedBox(width: 8), Text('Mở thư mục')]),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(children: [Icon(Icons.delete_outline, size: 18, color: Colors.red), SizedBox(width: 8), Text('Xoá', style: TextStyle(color: Colors.red))]),
                    ),
                  ],
                ),
                onTap: () => _open(f),
              ),
            ),
          ],
        ],
      );
      final isMobile = c.maxWidth < 800;
      final detail = _selected == null ? const SizedBox() : _detail(context, isMobile: isMobile);
      if (isMobile) {
        // the phone's back button goes from an open record back to the list instead of closing the app
        return _selected == null
            ? list
            : PopScope(canPop: false, onPopInvokedWithResult: (_, _) => setState(() => _selected = null), child: detail);
      }
      return Row(children: [SizedBox(width: 320, child: list), const VerticalDivider(width: 1), Expanded(child: detail)]);
    });
  }

  /// Top of the list: "new folder" in the main list, or the way back plus the folder name inside a folder.
  Widget _folderBar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_inFolder) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          IconButton(
            tooltip: 'Quay lại tất cả bản ghi',
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              _dir = _root;
              _selected = null;
              _reload();
            },
          ),
          const Icon(Icons.folder_open, size: 20, color: brandA),
          const SizedBox(width: 8),
          Expanded(child: Text(_name(_dir!), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16), overflow: TextOverflow.ellipsis)),
          IconButton(tooltip: 'Từ điển riêng của thư mục', icon: const Icon(Icons.spellcheck), onPressed: () => _editFolderGlossary(_dir!)),
          IconButton(
            tooltip: 'Tóm tắt cả thư mục thành một tài liệu',
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_stories_outlined),
            onPressed: _busy ? null : () => _summarizeFolder(_dir!),
          ),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(spacing: 8, runSpacing: 6, children: [
          OutlinedButton.icon(
            onPressed: _createFolder,
            icon: const Icon(Icons.create_new_folder_outlined, size: 18),
            label: const Text('Thư mục mới'),
            style: OutlinedButton.styleFrom(foregroundColor: cs.primary),
          ),
          OutlinedButton.icon(onPressed: _openRoot, icon: const Icon(Icons.folder_open, size: 18), label: const Text('Mở thư mục bản ghi')),
          OutlinedButton.icon(onPressed: _backup, icon: const Icon(Icons.archive_outlined, size: 18), label: const Text('Sao lưu (zip)')),
          OutlinedButton.icon(onPressed: _restore, icon: const Icon(Icons.unarchive_outlined, size: 18), label: const Text('Khôi phục')),
        ]),
      ),
    );
  }

  Widget _folderTile(BuildContext context, Directory d) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.folder_rounded, color: brandA),
        title: Text(_name(d), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${_countIn(d)} bản ghi', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        trailing: PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert, size: 20),
          onSelected: (a) {
            if (a == 'rename') _renameFolder(d);
            if (a == 'delete') _deleteFolder(d);
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'rename', child: Row(children: [Icon(Icons.drive_file_rename_outline, size: 18), SizedBox(width: 8), Text('Đổi tên')])),
            PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.folder_delete_outlined, size: 18, color: Colors.red), SizedBox(width: 8), Text('Xoá thư mục', style: TextStyle(color: Colors.red))])),
          ],
        ),
        onTap: () {
          _dir = d;
          _selected = null;
          _reload();
        },
      ),
    );
  }

  Widget _detail(BuildContext context, {required bool isMobile}) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (isMobile)
            IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: 'Quay lại',
              onPressed: () => setState(() => _selected = null),
            ),
          Expanded(
            child: InkWell(
              onTap: () => _rename(_selected!),
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _title(_selected!),
                        style: isMobile ? Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold) : Theme.of(context).textTheme.titleLarge,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(Icons.edit_outlined, size: 16, color: cs.outline),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Sao chép bản ghi',
            icon: const Icon(Icons.copy, size: 20),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _transcript));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã sao chép nội dung')));
            },
          ),
          PopupMenuButton<String>(
            tooltip: 'Tuỳ chọn',
            icon: const Icon(Icons.more_vert),
            onSelected: (action) {
              if (action == 'rename') _rename(_selected!);
              if (action == 'move') _chooseFolderFor(_selected!);
              if (action == 'docx') _export('docx');
              if (action == 'md') _export('md');
              if (action == 'srt') _export('srt');
              if (action == 'open') _openFile(_selected!);
              if (action == 'folder') _openFolder(_selected!);
              if (action == 'delete') _delete();
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'rename', child: Row(children: [Icon(Icons.drive_file_rename_outline, size: 18), SizedBox(width: 8), Text('Đổi tên')])),
              const PopupMenuItem(value: 'move', child: Row(children: [Icon(Icons.drive_file_move_outlined, size: 18), SizedBox(width: 8), Text('Chuyển vào thư mục…')])),
              const PopupMenuItem(value: 'docx', child: Row(children: [Icon(Icons.description_outlined, size: 18), SizedBox(width: 8), Text('Xuất Word (.docx)')])),
              const PopupMenuItem(value: 'md', child: Row(children: [Icon(Icons.article_outlined, size: 18), SizedBox(width: 8), Text('Xuất Markdown (.md)')])),
              const PopupMenuItem(value: 'srt', child: Row(children: [Icon(Icons.subtitles_outlined, size: 18), SizedBox(width: 8), Text('Xuất phụ đề (.srt)')])),
              if (Platform.isWindows) ...const [
                PopupMenuItem(value: 'open', child: Row(children: [Icon(Icons.open_in_new, size: 18), SizedBox(width: 8), Text('Mở file TXT')])),
                PopupMenuItem(value: 'folder', child: Row(children: [Icon(Icons.folder_open, size: 18), SizedBox(width: 8), Text('Mở thư mục')])),
              ],
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.delete_outline, size: 18, color: Colors.red), SizedBox(width: 8), Text('Xoá bản ghi', style: TextStyle(color: Colors.red))])),
            ],
          ),
        ]),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilledButton.icon(
              onPressed: _busy ? null : _summarize,
              icon: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome),
              label: Text(_busy ? 'Đang lập biên bản…' : (_summary.isEmpty ? 'Tóm tắt bằng AI' : 'Tóm tắt lại')),
            ),
            PopupMenuButton<StudyKind>(
              tooltip: 'Tạo tài liệu để tự học từ bản ghi này',
              enabled: _studyBusy == null,
              onSelected: _makeStudy,
              itemBuilder: (_) => [
                for (final k in StudyKind.values)
                  PopupMenuItem(
                    value: k,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_study.containsKey(k) ? '${k.title} (tạo lại)' : k.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(k.hint, style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.outline)),
                    ]),
                  ),
              ],
              child: Chip(
                avatar: _studyBusy != null
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.school_outlined, size: 18),
                label: Text(_studyBusy != null ? 'Đang tạo: ${_studyBusy!.title}…' : 'Học tập ▾'),
              ),
            ),
            ChoiceChip(
              label: const Text('Chi tiết đầy đủ'),
              selected: widget.settings.summaryDetail == summaryFull,
              onSelected: _busy ? null : (_) => setState(() => widget.settings.set('summaryDetail', summaryFull)),
            ),
            ChoiceChip(
              label: const Text('Ngắn gọn'),
              selected: widget.settings.summaryDetail == summaryShort,
              onSelected: _busy ? null : (_) => setState(() => widget.settings.set('summaryDetail', summaryShort)),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(children: [
            if (_summary.isNotEmpty)
              Card(
                color: cs.primaryContainer.withValues(alpha: 0.35),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const Icon(Icons.auto_awesome, size: 18),
                      const SizedBox(width: 6),
                      Text(widget.settings.summaryDetail == summaryFull ? 'Biên bản chi tiết' : 'Tóm tắt', style: const TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      IconButton(
                          tooltip: 'Sao chép tóm tắt',
                          icon: const Icon(Icons.copy, size: 18),
                          onPressed: () => Clipboard.setData(ClipboardData(text: _summary))),
                    ]),
                    MarkdownView(_summary),
                  ]),
                ),
              ),
            for (final k in StudyKind.values)
              if (_study.containsKey(k))
                Card(
                  child: ExpansionTile(
                    leading: const Icon(Icons.school_outlined),
                    title: Text(k.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: Wrap(spacing: 4, children: [
                          if (k == StudyKind.cards)
                            TextButton.icon(onPressed: _exportAnki, icon: const Icon(Icons.upload_file, size: 18), label: const Text('Xuất cho Anki')),
                          TextButton.icon(
                              onPressed: () => Clipboard.setData(ClipboardData(text: _study[k]!)),
                              icon: const Icon(Icons.copy, size: 18),
                              label: const Text('Sao chép')),
                        ]),
                      ),
                      MarkdownView(_study[k]!),
                    ],
                  ),
                ),
            const SizedBox(height: 12),
            Text('Bản ghi', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            SelectableText(_transcript, style: const TextStyle(fontSize: 14, height: 1.5)),
          ]),
        ),
      ]),
    );
  }
}
