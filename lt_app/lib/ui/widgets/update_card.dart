import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/system/updater.dart';

/// "Cập nhật ứng dụng" card: shows the running version, checks GitHub Releases, downloads and starts the installer.
/// Set the LT_UPDATE_API environment variable to point the check at a local fake server for testing.
class UpdateCard extends StatefulWidget {
  const UpdateCard({super.key, this.updater, this.currentVersion, this.installer, this.exitApp});
  final Updater? updater;
  final String? currentVersion; // tests inject it; the app reads it from the package
  final Future<void> Function(File setup)? installer; // tests replace the real "run setup.exe"
  final void Function()? exitApp;

  @override
  State<UpdateCard> createState() => _UpdateCardState();
}

enum _Phase { idle, checking, upToDate, available, downloading, error }

class _UpdateCardState extends State<UpdateCard> {
  late final Updater _updater = widget.updater ??
      Updater(apiBase: Platform.environment['LT_UPDATE_API'] ?? 'https://api.github.com');
  var _phase = _Phase.idle;
  String _current = '';
  UpdateInfo? _info;
  double _progress = 0;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    final v = widget.currentVersion ?? (await PackageInfo.fromPlatform()).version;
    if (mounted) setState(() => _current = v);
  }

  Future<void> _check() async {
    setState(() => _phase = _Phase.checking);
    try {
      final info = await _updater.check(_current);
      if (!mounted) return;
      setState(() {
        _info = info;
        _phase = info == null ? _Phase.upToDate : _Phase.available;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Không kiểm tra được (kiểm tra kết nối mạng): $e';
          _phase = _Phase.error;
        });
      }
    }
  }

  Future<void> _install() async {
    final info = _info!;
    if (Platform.isAndroid) {
      // Android cannot install a file silently; the browser downloads it and the system installer takes over.
      await launchUrl(Uri.parse(info.assetUrl), mode: LaunchMode.externalApplication);
      return;
    }
    setState(() {
      _phase = _Phase.downloading;
      _progress = 0;
    });
    try {
      final dir = Directory.systemTemp; // only reached on Windows; Android hands the URL to the browser
      final file = await _updater.download(info, '${dir.path}${Platform.pathSeparator}${info.assetName}',
          onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      if (widget.installer != null) {
        await widget.installer!(file);
      } else {
        await Process.start(file.path, [], mode: ProcessStartMode.detached);
      }
      // the installer replaces our files, so we must be gone before it copies
      (widget.exitApp ?? () => exit(0))();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Cập nhật thất bại: $e';
          _phase = _Phase.error;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final info = _info;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Cập nhật ứng dụng', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text('Phiên bản hiện tại: ${_current.isEmpty ? '...' : _current}',
                style: TextStyle(color: cs.outline, fontSize: 13)),
            const SizedBox(height: 12),
            if (_phase == _Phase.upToDate)
              const _Line(Icons.check_circle, Colors.green, 'Bạn đang dùng bản mới nhất.'),
            if (_phase == _Phase.error) _Line(Icons.error_outline, Colors.orange, _error),
            if (_phase == _Phase.available && info != null) ...[
              _Line(Icons.new_releases, cs.primary, 'Có bản mới ${info.version}'),
              if (info.notes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_plainNotes(info.notes), maxLines: 8, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                ),
              const SizedBox(height: 10),
            ],
            if (_phase == _Phase.downloading) ...[
              LinearProgressIndicator(value: _progress < 0 ? null : _progress),
              const SizedBox(height: 6),
              Text(_progress < 0 ? 'Đang tải...' : 'Đang tải ${(_progress * 100).round()}%. App sẽ tự đóng để cài đặt.'),
            ] else
              // Wrap, not Row: on a narrow phone the two buttons do not fit side by side
              Wrap(spacing: 10, runSpacing: 8, children: [
                if (_phase == _Phase.available)
                  FilledButton.icon(
                    icon: const Icon(Icons.download),
                    label: Text(Platform.isAndroid ? 'Tải bản mới' : 'Tải và cài đặt'),
                    onPressed: _install,
                  ),
                OutlinedButton.icon(
                  icon: _phase == _Phase.checking
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.refresh),
                  label: Text(_phase == _Phase.checking ? 'Đang kiểm tra...' : 'Kiểm tra cập nhật'),
                  onPressed: _phase == _Phase.checking || _current.isEmpty ? null : _check,
                ),
              ]),
          ]),
        ),
      ),
    );
  }
}

/// GitHub release notes are Markdown; the card shows plain text, so drop the markers and blank lines.
String _plainNotes(String md) => md
    .split('\n')
    .map((l) => l.replaceAll('**', '').replaceFirst(RegExp(r'^\s*#+\s*'), '').replaceFirst(RegExp(r'^\s*[-*]\s+'), '• ').trimRight())
    .where((l) => l.isNotEmpty)
    .join('\n');

class _Line extends StatelessWidget {
  const _Line(this.icon, this.color, this.text);
  final IconData icon;
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ]);
}
