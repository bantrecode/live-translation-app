import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ai_router.dart';
import '../core/engine.dart';
import '../core/export.dart';
import '../core/services.dart';

/// Saved transcripts, with AI summary kept next to each file as `<name>.summary.md`.
class RecordsPage extends StatefulWidget {
  const RecordsPage({super.key, required this.settings, required this.engine});
  final Settings settings;
  final Engine engine;
  @override
  State<RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends State<RecordsPage> {
  var _files = <File>[];
  File? _selected;
  var _transcript = '';
  var _summary = '';
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _reload(select: widget.engine.lastSavedPath);
  }

  Future<void> _reload({String? select}) async {
    final dir = await recordsDir();
    final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.txt')).toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    if (!mounted) return;
    setState(() => _files = files);
    final pick = select != null
        ? files.where((f) => f.path == select).firstOrNull
        : (_selected != null && files.any((f) => f.path == _selected!.path) ? _selected : files.firstOrNull);
    if (pick != null) {
      await _open(pick);
    } else if (mounted) {
      setState(() => _selected = null);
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
          online: widget.engine.network.online.value);
      final text = '${r.value}\n\n— Tóm tắt bởi: ${r.by}';
      await _summaryFile(f).writeAsString(text);
      if (mounted && _selected?.path == f.path) setState(() => _summary = text);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Writes `<record>.md` or `<record>.srt` next to the transcript.
  Future<void> _export(String kind) async {
    final f = _selected!;
    final entries = parseTranscript(_transcript);
    if (entries.isEmpty) return;
    final base = f.path.substring(0, f.path.length - 4); // strip .txt
    final summary = _summary.replaceAll(RegExp(r'\n+— Tóm tắt bởi: .*$'), '');
    final out = File(kind == 'md' ? '$base.md' : '$base.srt');
    await out.writeAsString(kind == 'md' ? toMarkdown(entries, title: _title(f), summary: summary) : toSrt(entries));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Đã xuất: ${out.path}'),
      action: SnackBarAction(label: 'Mở thư mục', onPressed: () => Process.run('explorer', ['/select,', out.path.replaceAll('/', '\\')])),
    ));
  }

  Future<void> _delete() async {
    final f = _selected!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xoá bản ghi?'),
        content: const Text('Bản ghi và bản tóm tắt đi kèm sẽ bị xoá vĩnh viễn.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xoá')),
        ],
      ),
    );
    if (ok != true) return;
    f.deleteSync();
    if (_summaryFile(f).existsSync()) _summaryFile(f).deleteSync();
    _selected = null;
    await _reload();
  }

  String _title(File f) {
    final m = RegExp(r'meeting_(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})').firstMatch(f.path);
    return m == null ? f.uri.pathSegments.last : '${m[3]}/${m[2]}/${m[1]}  ${m[4]}:${m[5]}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_files.isEmpty) {
      return Center(child: Text('Chưa có bản ghi nào. Dừng một phiên dịch để lưu.', style: TextStyle(color: cs.outline)));
    }
    return LayoutBuilder(builder: (context, c) {
      final list = ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final f in _files)
            Card(
              color: f.path == _selected?.path ? cs.primaryContainer : null,
              child: ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(_title(f)),
                subtitle: _summaryFile(f).existsSync() ? const Text('Đã tóm tắt') : null,
                onTap: () => _open(f),
              ),
            ),
        ],
      );
      final detail = _selected == null ? const SizedBox() : _detail(context);
      if (c.maxWidth < 800) return _selected == null ? list : detail;
      return Row(children: [SizedBox(width: 300, child: list), const VerticalDivider(width: 1), Expanded(child: detail)]);
    });
  }

  Widget _detail(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(_title(_selected!), style: Theme.of(context).textTheme.titleLarge)),
          PopupMenuButton<String>(
            tooltip: 'Xuất file',
            icon: const Icon(Icons.ios_share),
            onSelected: _export,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'md', child: Text('Markdown (.md) — tóm tắt + nội dung')),
              PopupMenuItem(value: 'srt', child: Text('Phụ đề SRT (.srt) — tiếng Việt')),
            ],
          ),
          IconButton(tooltip: 'Mở thư mục', icon: const Icon(Icons.folder_open), onPressed: () => Process.run('explorer', [_selected!.parent.path.replaceAll('/', '\\')])),
          IconButton(tooltip: 'Sao chép bản ghi', icon: const Icon(Icons.copy), onPressed: () => Clipboard.setData(ClipboardData(text: _transcript))),
          IconButton(tooltip: 'Xoá', icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ]),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: _busy ? null : _summarize,
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome),
            label: Text(_summary.isEmpty ? 'Tóm tắt bằng AI' : 'Tóm tắt lại'),
          ),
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
                      const Text('Tóm tắt', style: TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      IconButton(
                          tooltip: 'Sao chép tóm tắt',
                          icon: const Icon(Icons.copy, size: 18),
                          onPressed: () => Clipboard.setData(ClipboardData(text: _summary))),
                    ]),
                    SelectableText(_summary, style: const TextStyle(fontSize: 15, height: 1.5)),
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
