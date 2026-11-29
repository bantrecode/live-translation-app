import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/ai/ai_router.dart';
import '../../core/engine/engine.dart';
import '../../core/data/export.dart';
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
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _reload(select: widget.engine.lastSavedPath);
  }

  static const _extras = ['.summary.md', '.docx', '.md', '.srt'];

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
        : (_selected != null && files.any((f) => f.path == _selected!.path) ? _selected : files.firstOrNull);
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
      _moveFile(f, _root!);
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
    final base = f.path.substring(0, f.path.length - 4);
    final newPath = _moveFile(f, target);
    final newBase = newPath.substring(0, newPath.length - 4);
    for (final ext in _extras) {
      final extra = File('$base$ext');
      if (extra.existsSync()) extra.renameSync('$newBase$ext');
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
    if (!mounted) return;
    setState(() {
      _selected = f;
      _transcript = t;
      _summary = s;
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
      // 1. Rename the main .txt file
      f.renameSync(newTxt.path);

      // 2. Rename associated .summary.md
      final oldSummary = _summaryFile(f);
      if (oldSummary.existsSync()) {
        oldSummary.renameSync(_summaryFile(newTxt).path);
      }

      // 3. Rename associated .docx, .md, .srt if they exist
      final oldBase = f.path.substring(0, f.path.length - 4);
      final newBase = newTxt.path.substring(0, newTxt.path.length - 4);
      for (final ext in ['.docx', '.md', '.srt']) {
        final oldF = File('$oldBase$ext');
        if (oldF.existsSync()) {
          oldF.renameSync('$newBase$ext');
        }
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
    f.deleteSync();
    final base = f.path.substring(0, f.path.length - 4);
    for (final ext in ['.summary.md', '.docx', '.md', '.srt']) {
      final extra = File('$base$ext');
      if (extra.existsSync()) extra.deleteSync();
    }
    _selected = null;
    await _reload();
  }

  String _title(File f) {
    final raw = f.uri.pathSegments.last;
    final name = raw.endsWith('.txt') ? raw.substring(0, raw.length - 4) : raw;
    final m = RegExp(r'^meeting_(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})$').firstMatch(name);
    if (m != null) {
      return '${m[3]}/${m[2]}/${m[1]}  ${m[4]}:${m[5]}';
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
                  child: Row(
                    children: [
                      Text(
                        _dateTimeSubtitle(f),
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                      if (_summaryFile(f).existsSync()) ...[
                        const SizedBox(width: 8),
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
      );
      final isMobile = c.maxWidth < 800;
      final detail = _selected == null ? const SizedBox() : _detail(context, isMobile: isMobile);
      if (isMobile) return _selected == null ? list : detail;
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
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: _createFolder,
          icon: const Icon(Icons.create_new_folder_outlined, size: 18),
          label: const Text('Thư mục mới'),
          style: OutlinedButton.styleFrom(foregroundColor: cs.primary),
        ),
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
