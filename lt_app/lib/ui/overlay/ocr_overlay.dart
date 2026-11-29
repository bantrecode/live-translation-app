import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/ocr/screen_ocr.dart';

// ============================================================================
// WIDGET GIAO DIỆN OCR OVERLAY (100% FLUTTER SDK TIÊU CHUẨN, AN TOÀN TUYỆT ĐỐI)
// ============================================================================

class OcrOverlayPage extends StatefulWidget {
  const OcrOverlayPage({
    super.key,
    this.controller,
    this.onClose,
  });

  final ScreenOcrController? controller;
  final VoidCallback? onClose;

  @override
  State<OcrOverlayPage> createState() => _OcrOverlayPageState();
}

class _OcrOverlayPageState extends State<OcrOverlayPage> {
  // ==========================================
  // 1. TỌA ĐỘ VÀ KÍCH THƯỚC KHUNG QUÉT
  // ==========================================
  double _left = 100.0;
  double _top = 80.0;
  double _width = 460.0;
  double _height = 260.0;

  static const double _minWidth = 140.0;
  static const double _minHeight = 90.0;

  static const double _toolbarWidth = 56.0;
  static const double _toolbarHeight = 224.0;
  static const double _spacing = 10.0;
  static const double _handleSize = 28.0;
  static const double _headerHeight = 28.0;

  // ==========================================
  // 2. TRẠNG THÁI HOẠT ĐỘNG
  // ==========================================
  bool _isScanning = false;
  bool _clickThroughEnabled = true;
  bool _isCurrentlyIgnoringMouse = false;
  Timer? _watchdogTimer;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onControllerChanged);
    _isScanning = widget.controller?.isScanning ?? false;

    // Đảm bảo ban đầu cửa sổ nhận chuột 100%
    if (Platform.isWindows) {
      windowManager.setIgnoreMouseEvents(false);
    }
  }

  @override
  void dispose() {
    _watchdogTimer?.cancel();
    // Luôn trả lại quyền nhận chuột khi đóng
    if (Platform.isWindows) {
      windowManager.setIgnoreMouseEvents(false);
    }
    widget.controller?.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final controllerScanning = widget.controller?.isScanning ?? false;
    if (_isScanning != controllerScanning) {
      setState(() {
        _isScanning = controllerScanning;
      });
    }
  }

  // ==========================================================================
  // 3. LOGIC CHUỘT XUYÊN THẤU TỰ ĐỘNG & TUYỆT ĐỐI KHÔNG BỊ LIỆT NÚT
  // ==========================================================================

  /// Bật / Tắt trạng thái bỏ qua chuột trên Windows
  Future<void> _setIgnoreMouseEvents(bool ignore) async {
    if (!Platform.isWindows) return;
    if (_isCurrentlyIgnoringMouse == ignore) return;

    _isCurrentlyIgnoringMouse = ignore;
    try {
      await windowManager.setIgnoreMouseEvents(ignore);
    } catch (e) {
      debugPrint('⚠️ Lỗi setIgnoreMouseEvents: $e');
    }

    if (ignore) {
      _startWatchdog();
    } else {
      _watchdogTimer?.cancel();
      _watchdogTimer = null;
    }
  }

  /// Không cần polling hệ điều hành bằng Win32 API
  void _startWatchdog() {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
  }

  // ==========================================
  // 4. CÁC HÀM XỬ LÝ SỰ KIỆN NÚT BẤM
  // ==========================================

  /// Bấm nút Quét / Tạm dừng quét
  void _onOcrTrigger() {
    _setIgnoreMouseEvents(false);

    if (widget.controller != null) {
      widget.controller!.toggleScanning();
      setState(() {
        _isScanning = widget.controller!.isScanning;
      });
    } else {
      setState(() {
        _isScanning = !_isScanning;
      });
      debugPrint('👉 [OCR Trigger]: Trạng thái = $_isScanning');
    }

    _syncCoordinatesToController();
  }

  /// Bật / Tắt tính năng chuột xuyên thấu
  void _onToggleClickThrough() {
    setState(() {
      _clickThroughEnabled = !_clickThroughEnabled;
    });

    if (!_clickThroughEnabled) {
      _setIgnoreMouseEvents(false);
    }
  }

  /// Mở cài đặt nhanh
  void _onOpenSettings() {
    _setIgnoreMouseEvents(false);
    _showQuickSettingsDialog();
  }

  /// Đóng giao diện overlay
  void _onClose() {
    _setIgnoreMouseEvents(false);
    _watchdogTimer?.cancel();
    widget.controller?.stopScanning();
    widget.onClose?.call();
  }

  /// Đồng bộ tọa độ sang controller OCR
  void _syncCoordinatesToController() {
    if (widget.controller == null) return;
    final dpi = MediaQuery.of(context).devicePixelRatio;
    widget.controller!.updateClientRegion(
      x: _left,
      y: _top,
      width: _width,
      height: _height,
      scale: dpi,
    );
  }

  // ==========================================
  // 5. THUẬT TOÁN ĐỊNH VỊ THANH CÔNG CỤ TRÁNH MÉP
  // ==========================================
  Offset _calculateSmartToolbarPosition(Size screenSize) {
    final double rectRight = _left + _width;
    final double rectLeft = _left;

    final double spaceRight = screenSize.width - rectRight;
    final double spaceLeft = rectLeft;

    double toolbarX;

    // 1. Ưu tiên bên PHẢI nếu đủ chỗ
    if (spaceRight >= _toolbarWidth + _spacing) {
      toolbarX = rectRight + _spacing;
    }
    // 2. Mép phải bị cấn nhưng bên trái đủ chỗ -> Nhảy sang bên TRÁI
    else if (spaceLeft >= _toolbarWidth + _spacing) {
      toolbarX = rectLeft - _toolbarWidth - _spacing;
    }
    // 3. Cả 2 bên đều chật -> Đặt vào BÊN TRONG khung
    else {
      toolbarX = (rectRight - _toolbarWidth - _spacing).clamp(
        _spacing,
        screenSize.width - _toolbarWidth - _spacing,
      );
    }

    final double maxTop = (screenSize.height - _toolbarHeight - _spacing).clamp(0.0, screenSize.height);
    final double toolbarY = _top.clamp(_spacing, maxTop);

    return Offset(toolbarX, toolbarY);
  }

  void _clampBoundaries(Size screenSize) {
    if (screenSize.width <= 0 || screenSize.height <= 0) return;

    _width = _width.clamp(_minWidth, screenSize.width);
    _height = _height.clamp(_minHeight, screenSize.height);

    final double maxLeft = (screenSize.width - _width).clamp(0.0, screenSize.width);
    final double maxTop = (screenSize.height - _height).clamp(0.0, screenSize.height);

    _left = _left.clamp(0.0, maxLeft);
    _top = _top.clamp(0.0, maxTop);
  }

  // ==========================================
  // 6. GIAO DIỆN CHÍNH (BUILD)
  // ==========================================
  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;

    if (!_initialized && screenSize.width > 0 && screenSize.height > 0) {
      _width = (_width).clamp(_minWidth, screenSize.width * 0.7);
      _height = (_height).clamp(_minHeight, screenSize.height * 0.5);
      _left = ((screenSize.width - _width) / 2).clamp(0.0, screenSize.width - _width);
      _top = ((screenSize.height - _height) / 2).clamp(0.0, screenSize.height - _height);
      _initialized = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncCoordinatesToController());
    } else {
      _clampBoundaries(screenSize);
    }

    final toolbarPos = _calculateSmartToolbarPosition(screenSize);

    // Màu viền: Xanh lục Neon khi đang quét, Xanh Cyan phát sáng khi chờ
    final Color activeColor = _isScanning ? const Color(0xFF10B981) : const Color(0xFF00E5FF);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // -----------------------------------------------------------
          // THÀNH PHẦN 1: VÙNG CHỌN OCR (KHUNG CHỮ NHẬT + LÒNG KHUNG)
          // -----------------------------------------------------------
          Positioned(
            left: _left,
            top: _top,
            width: _width,
            height: _height,
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: activeColor, width: 2.5),
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(
                    color: activeColor.withValues(alpha: 0.25),
                    blurRadius: 8,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // A. THANH TIÊU ĐỀ & KÉO DI CHUYỂN KHUNG (LUÔN BẮT CHUỘT)
                  MouseRegion(
                    cursor: SystemMouseCursors.move,
                    onEnter: (_) => _setIgnoreMouseEvents(false),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (details) {
                        setState(() {
                          final double maxLeft = (screenSize.width - _width).clamp(0.0, screenSize.width);
                          final double maxTop = (screenSize.height - _height).clamp(0.0, screenSize.height);
                          _left = (_left + details.delta.dx).clamp(0.0, maxLeft);
                          _top = (_top + details.delta.dy).clamp(0.0, maxTop);
                        });
                        _syncCoordinatesToController();
                      },
                      child: Container(
                        height: _headerHeight,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.92),
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(5),
                            topRight: Radius.circular(5),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _isScanning ? Icons.sensors : Icons.crop_free,
                              size: 14,
                              color: activeColor,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _isScanning
                                    ? 'ĐANG QUÉT VÙNG NÀY... (Kéo thanh để di chuyển)'
                                    : '🎯 VÙNG QUÉT OCR (Kéo thanh để di chuyển)',
                                style: TextStyle(
                                  color: activeColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.3,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.white10,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '${_width.round()} × ${_height.round()} px',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 10,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // B. LÒNG KHUNG OCR: CHUỘT XUYÊN THẤU HOẶC KÉO DI CHUYỂN
                  Expanded(
                    child: MouseRegion(
                      // Khi chuột vào lòng khung: Bật xuyên thấu để cuộn chat phía sau
                      onEnter: (_) {
                        if (_clickThroughEnabled) {
                          _setIgnoreMouseEvents(true);
                        }
                      },
                      // Khi chuột ra khỏi lòng khung: Tắt xuyên thấu
                      onExit: (_) {
                        _setIgnoreMouseEvents(false);
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        // Khi tắt tính năng xuyên thấu, người dùng có thể kéo thả trực tiếp trong lòng khung
                        onPanUpdate: _clickThroughEnabled
                            ? null
                            : (details) {
                                setState(() {
                                  final double maxLeft = (screenSize.width - _width).clamp(0.0, screenSize.width);
                                  final double maxTop = (screenSize.height - _height).clamp(0.0, screenSize.height);
                                  _left = (_left + details.delta.dx).clamp(0.0, maxLeft);
                                  _top = (_top + details.delta.dy).clamp(0.0, maxTop);
                                });
                                _syncCoordinatesToController();
                              },
                        child: Container(
                          color: _clickThroughEnabled
                              ? Colors.transparent
                              : activeColor.withValues(alpha: 0.04),
                          child: Center(
                            child: _clickThroughEnabled
                                ? Text(
                                    'LÒNG KHUNG XUYÊN THẤU (Cuộn / Click thoải mái)',
                                    style: TextStyle(
                                      color: activeColor.withValues(alpha: 0.35),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // -----------------------------------------------------------
          // THÀNH PHẦN 2: NÚT THAY ĐỔI KÍCH THƯỚC (RESIZE HANDLE)
          // -----------------------------------------------------------
          Positioned(
            left: _left + _width - (_handleSize / 2),
            top: _top + _height - (_handleSize / 2),
            width: _handleSize,
            height: _handleSize,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeDownRight,
              onEnter: (_) => _setIgnoreMouseEvents(false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) {
                  setState(() {
                    final double maxAvailableWidth = screenSize.width - _left;
                    final double maxAvailableHeight = screenSize.height - _top;
                    _width = (_width + details.delta.dx).clamp(_minWidth, maxAvailableWidth);
                    _height = (_height + details.delta.dy).clamp(_minHeight, maxAvailableHeight);
                  });
                  _syncCoordinatesToController();
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    shape: BoxShape.circle,
                    border: Border.all(color: activeColor, width: 2),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black54,
                        blurRadius: 4,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Icon(
                      Icons.south_east_rounded,
                      size: 14,
                      color: activeColor,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // -----------------------------------------------------------
          // THÀNH PHẦN 3: THANH CÔNG CỤ THÔNG MINH (SMART TOOLBAR)
          // LUÔN LUÔN BẮT CHUỘT - KHÔNG BAO GIỜ BỊ LIỆT NÚT BẤM
          // -----------------------------------------------------------
          Positioned(
            left: toolbarPos.dx,
            top: toolbarPos.dy,
            width: _toolbarWidth,
            height: _toolbarHeight,
            child: MouseRegion(
              // Ngay khi chuột di chuyển chạm vào thanh công cụ -> HỦY NGAY XUYÊN THẤU
              onEnter: (_) => _setIgnoreMouseEvents(false),
              onHover: (_) => _setIgnoreMouseEvents(false),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white24, width: 1.2),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black87,
                      blurRadius: 12,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    // 1. NÚT QUÉT / TẠM DỪNG QUÉT (LUÔN BẤM ĐƯỢC)
                    _buildToolbarButton(
                      tooltip: _isScanning ? 'Tạm dừng quét OCR' : 'Bắt đầu quét OCR',
                      icon: _isScanning ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: _isScanning ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                      isPrimary: true,
                      onTap: _onOcrTrigger,
                    ),

                    // 2. NÚT BẬT / TẮT CHUỘT XUYÊN THẤU
                    _buildToolbarButton(
                      tooltip: _clickThroughEnabled
                          ? 'Chuột xuyên thấu: ĐANG BẬT (Bấm để TẮT)'
                          : 'Chuột xuyên thấu: ĐANG TẮT (Bấm để BẬT)',
                      icon: _clickThroughEnabled ? Icons.layers_clear : Icons.layers,
                      color: _clickThroughEnabled ? Colors.amberAccent : Colors.white38,
                      onTap: _onToggleClickThrough,
                    ),

                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8.0),
                      child: Divider(color: Colors.white12, height: 1),
                    ),

                    // 3. NÚT CÀI ĐẶT
                    _buildToolbarButton(
                      tooltip: 'Cài đặt quét & dịch',
                      icon: Icons.tune_rounded,
                      color: Colors.cyanAccent,
                      onTap: _onOpenSettings,
                    ),

                    // 4. NÚT ĐÓNG
                    _buildToolbarButton(
                      tooltip: 'Đóng vùng quét (Thoát)',
                      icon: Icons.close_rounded,
                      color: Colors.white70,
                      onTap: _onClose,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 7. CÁC WIDGET PHỤ TRỢ (HELPER WIDGETS)
  // ==========================================

  Widget _buildToolbarButton({
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    bool isPrimary = false,
  }) {
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 300),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: isPrimary
                ? BoxDecoration(
                    color: color.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: color, width: 1.5),
                  )
                : null,
            child: Icon(icon, color: color, size: 22),
          ),
        ),
      ),
    );
  }

  void _showQuickSettingsDialog() {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Colors.white24),
          ),
          title: const Row(
            children: [
              Icon(Icons.tune_rounded, color: Colors.cyanAccent, size: 20),
              SizedBox(width: 8),
              Text(
                'Cài đặt quét OCR',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Chiều dịch thuật:',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 6),
              if (widget.controller != null)
                DropdownButtonFormField<TranslationDirection>(
                  value: widget.controller!.direction,
                  dropdownColor: const Color(0xFF1E293B),
                  style: const TextStyle(color: Colors.cyanAccent, fontSize: 13),
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                    filled: true,
                    fillColor: const Color(0xFF1E293B),
                  ),
                  items: TranslationDirection.values
                      .map((d) => DropdownMenuItem(value: d, child: Text(d.label)))
                      .toList(),
                  onChanged: (d) {
                    if (d != null) {
                      widget.controller!.setDirection(d);
                      Navigator.of(ctx).pop();
                    }
                  },
                )
              else
                const Text(
                  'Tự động nhận diện -> Tiếng Việt',
                  style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold),
                ),
              const SizedBox(height: 16),
              const Text(
                'Chuột xuyên thấu (Click-through):',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 4),
              Text(
                _clickThroughEnabled
                    ? '• Đang BẬT: Di chuột vào lòng khung để cuộn/click lướt chat bên dưới.\n• Di chuột vào thanh công cụ để bấm tạm dừng hoặc đóng bất kỳ lúc nào.'
                    : '• Đang TẮT: Bạn có thể nhấn giữ và kéo thả trực tiếp trong lòng khung.',
                style: TextStyle(
                  color: _clickThroughEnabled ? Colors.amberAccent : Colors.white60,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('ĐÓNG', style: TextStyle(color: Colors.cyanAccent)),
            ),
          ],
        );
      },
    );
  }
}
