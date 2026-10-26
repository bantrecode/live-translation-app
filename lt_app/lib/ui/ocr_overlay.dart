import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../core/screen_ocr.dart';

/// Giao diện lớp phủ quét OCR toàn màn hình (Screen OCR Overlay).
/// 
/// ĐẶC BIỆT CHÚ TRỌNG TÍNH AN TOÀN HỆ THỐNG:
/// - 100% sử dụng Flutter SDK & standard Flutter APIs sạch (Widgets gốc, không can thiệp sâu).
/// - KHÔNG sử dụng `dart:ffi`, KHÔNG gọi trực tiếp Win32 hooks/DLLs hệ thống (`user32.dll`, `GetCursorPos`...).
/// - KHÔNG chạy vòng lặp ngầm (polling timer) quét chuột của hệ điều hành.
/// - Đảm bảo ứng dụng hoàn toàn trong sạch, không bị các phần mềm quản lý doanh nghiệp,
///   EDR, hay Antivirus (Defender, CrowdStrike, SentinelOne...) cảnh báo nhầm là mã độc/keylogger.
class OcrOverlayPage extends StatefulWidget {
  const OcrOverlayPage({
    super.key,
    this.controller,
    this.onClose,
  });

  /// Bộ điều khiển OCR hệ thống
  final ScreenOcrController? controller;

  /// Callback khi người dùng nhấn nút Đóng trên thanh công cụ
  final VoidCallback? onClose;

  @override
  State<OcrOverlayPage> createState() => _OcrOverlayPageState();
}

class _OcrOverlayPageState extends State<OcrOverlayPage> {
  // ==========================================
  // 1. BIẾN TRẠNG THÁI TỌA ĐỘ VÀ KÍCH THƯỚC
  // ==========================================
  /// Tọa độ góc trên bên trái của khung OCR
  double _left = 120.0;
  double _top = 100.0;

  /// Kích thước chiều rộng và chiều cao của khung OCR
  double _width = 460.0;
  double _height = 260.0;

  /// Giới hạn kích thước tối thiểu để khung không bị thu nhỏ về 0
  static const double _minWidth = 140.0;
  static const double _minHeight = 90.0;

  /// Kích thước thanh công cụ thông minh (Smart Toolbar)
  static const double _toolbarWidth = 56.0;
  static const double _toolbarHeight = 224.0;

  /// Khoảng đệm an toàn giữa khung OCR và thanh công cụ
  static const double _spacing = 10.0;

  /// Kích thước nút Resize góc dưới bên phải
  static const double _handleSize = 28.0;

  /// Chiều cao thanh tiêu đề kéo thả của khung OCR
  static const double _headerHeight = 28.0;

  // ==========================================
  // 2. BIẾN TRẠNG THÁI TÍNH NĂNG
  // ==========================================
  /// Trạng thái đang quét OCR hay tạm dừng
  bool _isScanning = false;

  /// Chế độ chuột xuyên thấu (Click-through) đang được kích hoạt hay không
  bool _isClickThroughActive = false;

  /// Đã khởi tạo vị trí ban đầu theo màn hình hay chưa
  bool _initialized = false;

  /// FocusNode để bắt phím tắt thoát xuyên thấu (Esc / F2) một cách chuẩn chỉ
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onControllerChanged);
    _isScanning = widget.controller?.isScanning ?? false;
  }

  @override
  void dispose() {
    // Luôn đảm bảo hoàn trả quyền nhận chuột bình thường cho cửa sổ khi đóng
    if (Platform.isWindows) {
      windowManager.setIgnoreMouseEvents(false);
    }
    _focusNode.dispose();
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
  // 3. XỬ LÝ CHUỘT XUYÊN THẤU AN TOÀN (SAFE CLICK-THROUGH / PASS-THROUGH)
  // ==========================================================================

  /// Bật / Tắt chế độ chuột xuyên thấu qua cửa sổ.
  /// Sử dụng API tiêu chuẩn của `window_manager`, không can thiệp bộ nhớ hay hooking.
  Future<void> _setClickThrough(bool enable) async {
    if (!Platform.isWindows) return;
    if (_isClickThroughActive == enable) return;

    setState(() {
      _isClickThroughActive = enable;
    });

    try {
      // Khi bật xuyên thấu: Sự kiện click/cuộn chuột lọt xuống ứng dụng chat phía sau
      // Cửa sổ vẫn giữ tiêu điểm bàn phím để nhận phím Escape / F2 mở khóa lại
      await windowManager.setIgnoreMouseEvents(enable);
    } catch (e) {
      debugPrint('⚠️ Lỗi gọi windowManager.setIgnoreMouseEvents: $e');
    }
  }

  /// Tắt chế độ xuyên thấu và quay lại trạng thái tương tác đầy đủ
  void _disableClickThrough() {
    if (_isClickThroughActive) {
      _setClickThrough(false);
    }
  }

  // ==========================================
  // 4. CÁC HÀM XỬ LÝ SỰ KIỆN VÀ CALLBACKS
  // ==========================================

  /// Kích hoạt / Tạm dừng quét OCR
  void _onOcrTrigger() {
    setState(() {
      _isScanning = !_isScanning;
    });

    if (widget.controller != null) {
      widget.controller!.toggleScanning();
    } else {
      debugPrint('👉 [OCR Trigger]: Trạng thái quét = $_isScanning');
    }

    _syncCoordinatesToController();
  }

  /// Nút chuyển đổi nhanh chế độ Xuyên thấu
  void _onToggleClickThrough() {
    _setClickThrough(!_isClickThroughActive);
  }

  /// Mở hộp thoại cài đặt nhanh
  void _onOpenSettings() {
    _disableClickThrough();
    _showQuickSettingsDialog();
  }

  /// Đóng giao diện overlay
  void _onClose() {
    _disableClickThrough();
    if (_isScanning) {
      widget.controller?.stopScanning();
      _isScanning = false;
    }
    widget.onClose?.call();
  }

  /// Đồng bộ tọa độ vật lý sang bộ điều khiển OCR hệ thống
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
  // 5. THUẬT TOÁN ĐỊNH VỊ THANH CÔNG CỤ THÔNG MINH
  // ==========================================

  /// Tính toán tọa độ hiển thị thanh công cụ tránh mép màn hình:
  /// - Mặc định: Nằm bên PHẢI khung chữ nhật OCR.
  /// - Tự động đảo hướng: Nếu mép phải không đủ chỗ -> Nhảy sang bên TRÁI.
  /// - Trường hợp đặc biệt (Sát cả 2 mép): Đẩy thanh công cụ vào hẳn BÊN TRONG khung.
  Offset _calculateSmartToolbarPosition(Size screenSize) {
    final double rectRight = _left + _width;
    final double rectLeft = _left;

    final double spaceRight = screenSize.width - rectRight;
    final double spaceLeft = rectLeft;

    double toolbarX;

    // 1. Kiểm tra bên phải: Có đủ chỗ cho chiều rộng thanh công cụ + khoảng đệm không?
    if (spaceRight >= _toolbarWidth + _spacing) {
      toolbarX = rectRight + _spacing;
    }
    // 2. Mép phải bị cấn nhưng mép trái đủ chỗ -> Tự động nhảy sang bên TRÁI
    else if (spaceLeft >= _toolbarWidth + _spacing) {
      toolbarX = rectLeft - _toolbarWidth - _spacing;
    }
    // 3. Khung OCR chiếm gần hết màn hình (cả 2 bên đều chật) -> Đẩy vào BÊN TRONG khung
    else {
      toolbarX = (rectRight - _toolbarWidth - _spacing).clamp(
        _spacing,
        screenSize.width - _toolbarWidth - _spacing,
      );
    }

    // Căn lề theo đỉnh (Top) của khung OCR, đồng thời giới hạn không để tràn mép trên/dưới
    final double maxTop = (screenSize.height - _toolbarHeight - _spacing).clamp(0.0, screenSize.height);
    final double toolbarY = _top.clamp(_spacing, maxTop);

    return Offset(toolbarX, toolbarY);
  }

  /// Ràng buộc khung OCR nằm hoàn toàn trong phạm vi vật lý của màn hình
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
  // 6. HÀM BUILD GIAO DIỆN (WIDGET TREE)
  // ==========================================
  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;

    // Khởi tạo vị trí chính giữa màn hình ở lần đầu tiên render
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

    // Màu viền: Xanh lục Neon khi đang quét, Vàng Hổ phách khi đang khóa xuyên thấu, Xanh Cyan khi chờ
    final Color activeColor = _isScanning
        ? const Color(0xFF10B981)
        : (_isClickThroughActive ? Colors.amberAccent : const Color(0xFF00E5FF));

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      // Bắt phím tắt Escape hoặc F2 để mở khóa chuột an toàn mà không cần hook native
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.escape ||
              event.logicalKey == LogicalKeyboardKey.f2) {
            _disableClickThrough();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // -----------------------------------------------------------
            // THÀNH PHẦN 1: VÙNG CHỌN OCR (KHUNG CHỮ NHẬT + KÉO DI CHUYỂN)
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
                    // A. THANH TIÊU ĐỀ & KÉO DI CHUYỂN KHUNG
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: _isClickThroughActive
                          ? null // Khi đang khóa xuyên thấu thì cố định khung
                          : (details) {
                              setState(() {
                                final double maxLeft = (screenSize.width - _width).clamp(0.0, screenSize.width);
                                final double maxTop = (screenSize.height - _height).clamp(0.0, screenSize.height);
                                _left = (_left + details.delta.dx).clamp(0.0, maxLeft);
                                _top = (_top + details.delta.dy).clamp(0.0, maxTop);
                              });
                              _syncCoordinatesToController();
                            },
                      child: MouseRegion(
                        cursor: _isClickThroughActive ? SystemMouseCursors.basic : SystemMouseCursors.move,
                        child: Container(
                          height: _headerHeight,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A).withValues(alpha: 0.9),
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(5),
                              topRight: Radius.circular(5),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _isScanning
                                    ? Icons.sensors
                                    : (_isClickThroughActive ? Icons.lock_outline : Icons.crop_free),
                                size: 14,
                                color: activeColor,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _isClickThroughActive
                                      ? '🔒 ĐANG XUYÊN THẤU (Nhấn phím Esc hoặc F2 để mở khóa)'
                                      : '🎯 VÙNG QUÉT OCR (Kéo để di chuyển)',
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

                    // B. LÒNG KHUNG OCR: TRONG SUỐT HOÀN TOÀN
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        // Khi không bật xuyên thấu, người dùng có thể nhấn giữ bất kỳ đâu trong lòng khung để kéo
                        onPanUpdate: _isClickThroughActive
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
                        child: MouseRegion(
                          cursor: _isClickThroughActive ? SystemMouseCursors.basic : SystemMouseCursors.move,
                          child: Container(
                            color: _isClickThroughActive
                                ? Colors.transparent
                                : activeColor.withValues(alpha: 0.03),
                            child: Center(
                              child: _isClickThroughActive
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0F172A).withValues(alpha: 0.75),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.5)),
                                      ),
                                      child: const Text(
                                        '⚡ Chuột đang xuyên thấu (Cuộn / Click thoải mái)\nBấm Esc hoặc F2 trên bàn phím để chỉnh lại khung',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Colors.amberAccent,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          height: 1.4,
                                        ),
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
            if (!_isClickThroughActive)
              Positioned(
                left: _left + _width - (_handleSize / 2),
                top: _top + _height - (_handleSize / 2),
                width: _handleSize,
                height: _handleSize,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeDownRight,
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
            // -----------------------------------------------------------
            Positioned(
              left: toolbarPos.dx,
              top: toolbarPos.dy,
              width: _toolbarWidth,
              height: _toolbarHeight,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.94),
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
                    // 1. NÚT QUÉT OCR (PLAY / PAUSE)
                    _buildToolbarButton(
                      tooltip: _isScanning ? 'Tạm dừng quét OCR' : 'Bắt đầu quét OCR',
                      icon: _isScanning ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: _isScanning ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                      isPrimary: true,
                      onTap: _onOcrTrigger,
                    ),

                    // 2. NÚT KHÓA & BẬT/TẮT CHUỘT XUYÊN THẤU
                    _buildToolbarButton(
                      tooltip: _isClickThroughActive
                          ? 'Mở khóa khung (Tắt xuyên thấu)'
                          : 'Khóa khung & Bật chuột xuyên thấu (Phím tắt: Esc / F2)',
                      icon: _isClickThroughActive ? Icons.lock_open_rounded : Icons.layers_clear_rounded,
                      color: _isClickThroughActive ? Colors.amberAccent : Colors.cyanAccent,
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
                      color: Colors.white70,
                      onTap: _onOpenSettings,
                    ),

                    // 4. NÚT ĐÓNG
                    _buildToolbarButton(
                      tooltip: 'Đóng vùng quét',
                      icon: Icons.close_rounded,
                      color: Colors.white70,
                      onTap: _onClose,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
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
                'Chế độ chuột xuyên thấu (Click-through):',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 4),
              const Text(
                '• Bấm nút Khóa/Xuyên thấu trên thanh công cụ để cuộn lướt chat bên dưới.\n'
                '• Bấm phím ESC hoặc F2 trên bàn phím để mở khóa và chỉnh lại vị trí khung bất kỳ lúc nào.',
                style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.4),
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
