import 'dart:io';

import 'package:flutter/material.dart';

import '../core/screen_ocr.dart';

/// Floating transparent overlay with an adjustable Capture Frame on one side
/// and a rolling translation Sidebar on the other.
class OcrOverlayPage extends StatefulWidget {
  const OcrOverlayPage({
    super.key,
    required this.controller,
    required this.onClose,
  });

  final ScreenOcrController controller;
  final VoidCallback onClose;

  @override
  State<OcrOverlayPage> createState() => _OcrOverlayPageState();
}

class _OcrOverlayPageState extends State<OcrOverlayPage> {
  final GlobalKey _captureAreaKey = GlobalKey();
  final ScrollController _scrollController = ScrollController();
  double _sidebarWidth = 390;
  bool _autoScroll = true;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerUpdate);
    widget.controller.initLanguages();
    // Do NOT auto-start scanning. Wait until user setups frame and clicks Start.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateCaptureCoordinates();
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerUpdate);
    _scrollController.dispose();
    super.dispose();
  }

  void _onControllerUpdate() {
    if (!mounted) return;
    setState(() {});
    if (_autoScroll && widget.controller.items.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  void _updateCaptureCoordinates() {
    if (!mounted) return;
    try {
      final renderBox = _captureAreaKey.currentContext?.findRenderObject() as RenderBox?;
      if (renderBox == null || !renderBox.hasSize) return;

      final localPos = renderBox.localToGlobal(Offset.zero);
      final size = renderBox.size;
      final dpi = MediaQuery.of(context).devicePixelRatio;

      widget.controller.updateClientRegion(
        x: localPos.dx,
        y: localPos.dy,
        width: size.width,
        height: size.height,
        scale: dpi,
      );
    } catch (_) {}
  }

  Future<void> _openLogFile() async {
    final path = widget.controller.currentLogFilePath;
    if (path == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa có file log (file sẽ tự tạo khi có tin nhắn đầu tiên)')),
      );
      return;
    }
    if (Platform.isWindows) {
      await Process.run('explorer.exe', [path]);
    }
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateCaptureCoordinates());

    final c = widget.controller;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Capture Zone Column (Top Drag Bar is OUTSIDE, Hollow box below)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Drag Bar: completely OUTSIDE the capture box
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: const BorderRadius.only(topLeft: Radius.circular(8)),
                    border: Border(
                      bottom: BorderSide(
                        color: c.isScanning ? const Color(0xFF10B981) : Colors.cyanAccent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.open_with,
                        size: 18,
                        color: c.isScanning ? const Color(0xFF10B981) : Colors.cyanAccent,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          '🎯 Khung quét ô chat Teams / Zoom (Kéo thanh này để di chuyển)',
                          style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Text(
                          '${c.clientW.round()} x ${c.clientH.round()} px',
                          style: const TextStyle(color: Colors.cyanAccent, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),

                // Hollow Transparent Capture Hole: ZERO TEXT INSIDE, completely clear!
                Expanded(
                  child: Container(
                    key: _captureAreaKey,
                    decoration: BoxDecoration(
                      color: Colors.transparent,
                      border: Border.all(
                        color: c.isScanning ? const Color(0xFF10B981) : Colors.cyanAccent,
                        width: 3,
                      ),
                      borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(8)),
                    ),
                    // Intentionally completely empty child so nothing is drawn over the chat!
                  ),
                ),
              ],
            ),
          ),

          // Resizer divider
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragUpdate: (details) {
              setState(() {
                _sidebarWidth = (_sidebarWidth - details.delta.dx).clamp(320.0, 700.0);
              });
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              child: Container(
                width: 8,
                color: c.isScanning ? const Color(0xFF10B981).withValues(alpha: 0.5) : Colors.cyanAccent.withValues(alpha: 0.5),
              ),
            ),
          ),

          // 2. Rolling Translation Sidebar
          SizedBox(
            width: _sidebarWidth,
            child: _buildSidebar(c),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar(ScreenOcrController c) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A),
        border: Border(
          left: BorderSide(color: Colors.white24, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Sidebar Header
          _buildSidebarHeader(c),

          // Control & Action Bar
          _buildControlBar(c),

          const Divider(height: 1, color: Colors.white24),

          // Rolling Messages List
          Expanded(
            child: c.items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.chat_bubble_outline,
                            size: 48,
                            color: Colors.white.withValues(alpha: 0.3),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Chưa có tin nhắn mới',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Mỗi tin nhắn chỉ xuất hiện và dịch 1 lần duy nhất, không lặp lại.\nNhấn "BẮT ĐẦU QUÉT" để chạy.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    itemCount: c.items.length,
                    itemBuilder: (context, index) {
                      final item = c.items[index];
                      return _buildMessageCard(item, index);
                    },
                  ),
          ),

          const Divider(height: 1, color: Colors.white24),

          // Sidebar Footer: Log file info
          _buildSidebarFooter(c),
        ],
      ),
    );
  }

  Widget _buildSidebarHeader(ScreenOcrController c) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      color: const Color(0xFF1E293B),
      child: Row(
        children: [
          const Icon(Icons.translate, size: 22, color: Colors.cyanAccent),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Dịch ô chat Teams / Zoom (OCR)',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
            ),
          ),
          IconButton(
            tooltip: 'Đóng (Quay lại app chính)',
            icon: const Icon(Icons.close, size: 24, color: Colors.white),
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }

  Widget _buildControlBar(ScreenOcrController c) {
    return Container(
      padding: const EdgeInsets.all(12),
      color: const Color(0xFF131D31),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Step 1 / Step 2 Guide or Active Status Banner
          if (!c.isScanning)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.6)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.amberAccent, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '1. Kéo khung ngắm đè lên ô chat Teams/Zoom.\n2. Bấm "BẮT ĐẦU QUÉT" bên dưới.',
                      style: TextStyle(color: Colors.white, fontSize: 12, height: 1.3),
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF064E3B),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFF10B981)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.radio_button_checked, color: Color(0xFF10B981), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      c.status,
                      style: const TextStyle(color: Color(0xFF6EE7B7), fontWeight: FontWeight.bold, fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),

          // Big Prominent Primary Button
          SizedBox(
            height: 44,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: c.isScanning ? const Color(0xFFDC2626) : const Color(0xFF059669),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                elevation: 3,
              ),
              icon: Icon(c.isScanning ? Icons.pause_circle_filled : Icons.play_circle_fill, size: 22),
              label: Text(
                c.isScanning ? 'TẠM DỪNG QUÉT' : 'BẮT ĐẦU QUÉT',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, letterSpacing: 0.5),
              ),
              onPressed: c.toggleScanning,
            ),
          ),
          const SizedBox(height: 10),

          // Translation Direction Selector: Anh -> Việt, Tự động -> Việt, Việt -> Anh
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.white24),
            ),
            child: Row(
              children: [
                const Icon(Icons.swap_horiz, size: 16, color: Colors.cyanAccent),
                const SizedBox(width: 6),
                const Text('Chiều dịch: ', style: TextStyle(color: Colors.white70, fontSize: 12)),
                Expanded(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<TranslationDirection>(
                      value: c.direction,
                      isDense: true,
                      dropdownColor: const Color(0xFF1E293B),
                      style: const TextStyle(color: Colors.cyanAccent, fontSize: 12, fontWeight: FontWeight.bold),
                      items: TranslationDirection.values
                          .map((d) => DropdownMenuItem(value: d, child: Text(d.label)))
                          .toList(),
                      onChanged: (d) {
                        if (d != null) c.setDirection(d);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Dropdown: Interval
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: c.interval.inMilliseconds,
                      isDense: true,
                      dropdownColor: const Color(0xFF1E293B),
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                      items: const [
                        DropdownMenuItem(value: 1000, child: Text('Tần suất: 1.0 giây')),
                        DropdownMenuItem(value: 1500, child: Text('Tần suất: 1.5 giây')),
                        DropdownMenuItem(value: 2000, child: Text('Tần suất: 2.0 giây')),
                        DropdownMenuItem(value: 3000, child: Text('Tần suất: 3.0 giây')),
                      ],
                      onChanged: (ms) {
                        if (ms != null) c.setInterval(Duration(milliseconds: ms));
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Secondary Action Buttons: Open Log TXT & Clear
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                  ),
                  onPressed: _openLogFile,
                  icon: const Icon(Icons.description, size: 16, color: Colors.cyanAccent),
                  label: const Text('Mở file TXT', style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                  ),
                  onPressed: c.clearLogs,
                  icon: const Icon(Icons.delete_outline, size: 16, color: Colors.orangeAccent),
                  label: const Text('Xóa lịch sử', style: TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMessageCard(OcrLogItem item, int index) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Time and index
          Row(
            children: [
              const Icon(Icons.access_time, size: 14, color: Colors.cyanAccent),
              const SizedBox(width: 6),
              Text(
                '[${item.formattedTime}]',
                style: const TextStyle(color: Colors.cyanAccent, fontSize: 12, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              if (item.isTranslating)
                const Row(
                  children: [
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.amberAccent),
                    ),
                    SizedBox(width: 6),
                    Text('Đang dịch...', style: TextStyle(color: Colors.amberAccent, fontSize: 11)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Original Text
          SelectableText(
            item.original,
            style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.3),
          ),
          const SizedBox(height: 8),

          // Translated Text
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(6),
              border: Border(left: BorderSide(color: Colors.amberAccent.shade400, width: 3)),
            ),
            child: SelectableText(
              item.translated,
              style: TextStyle(
                color: item.isTranslating ? Colors.white38 : Colors.amberAccent.shade100,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebarFooter(ScreenOcrController c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      color: const Color(0xFF131D31),
      child: Row(
        children: [
          Expanded(
            child: Text(
              c.currentLogFilePath != null
                  ? 'Ghi log: ...${c.currentLogFilePath!.split(Platform.pathSeparator).last}'
                  : 'File log sẽ tạo khi quét được tin nhắn...',
              style: const TextStyle(color: Colors.white54, fontSize: 11),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          InkWell(
            onTap: () => setState(() => _autoScroll = !_autoScroll),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Row(
                children: [
                  Icon(
                    _autoScroll ? Icons.arrow_downward : Icons.pause_circle_outline,
                    size: 14,
                    color: _autoScroll ? Colors.cyanAccent : Colors.white38,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _autoScroll ? 'Tự cuộn' : 'Dừng cuộn',
                    style: TextStyle(color: _autoScroll ? Colors.cyanAccent : Colors.white38, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
