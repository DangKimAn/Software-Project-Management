import 'package:flutter/material.dart';
import '../../app/theme/app_motion.dart';
import '../../core/haptics/app_haptics.dart';

/// Lớp bọc tương tác thu nhỏ mượt mà khi nhấn giữ, tạo phản hồi xúc giác tự nhiên cho thẻ và nút.
///
/// A wrapper widget that scales down smoothly when pressed,
/// providing tactile spring feedback like iOS / Airbnb luxury cards.
class PressableScale extends StatefulWidget {
  /// Phần tử giao diện con nhận hiệu ứng thu phóng khi chạm.
  final Widget child;

  /// Hàm xử lý khi chạm nhả thành công; nếu `null`, widget dùng `Listener` thụ động không chặn cử chỉ con.
  final VoidCallback? onTap;

  /// Tỷ lệ thu nhỏ tối đa khi đang nhấn giữ (mặc định `0.97`).
  final double scaleDown;

  /// Thời lượng chuyển tiếp thu nhỏ khi chạm xuống (mặc định `110ms` sắc nét chuẩn iOS).
  final Duration duration;

  /// Đường cong nội suy tốc độ thu phóng.
  final Curve curve;

  /// Bật phản hồi xúc giác nhẹ (`AppHaptics.light`) khi chạm thành công.
  final bool enableHaptic;

  /// Khởi tạo lớp bọc phản hồi thu phóng khi nhấn.
  const PressableScale({
    super.key,
    required this.child,
    this.onTap,
    this.scaleDown = 0.97,
    this.duration = AppMotion.pressDown,
    this.curve = AppMotion.appleEaseOut,
    this.enableHaptic = false,
  });

  /// Tạo trạng thái điều khiển hoạt ảnh thu phóng theo sự kiện chạm.
  @override
  State<PressableScale> createState() => _PressableScaleState();
}

/// Trạng thái nội bộ điều phối `AnimationController` và `ScaleTransition` thuần composited khi nhấn xuống, nhả tay hoặc hủy cử chỉ.
class _PressableScaleState extends State<PressableScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    // Giải thuật thu phóng phản hồi chạm chuẩn Apple (`110ms` nhấn xuống / `180ms` bật nảy `appleSpringOut`):
    // Sử dụng `ScaleTransition` trực tiếp trên tầng Composited Layer để không rebuild cây widget con mỗi khung hình.
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      reverseDuration: AppMotion.fast,
    );
    _bindScale();
  }

  void _bindScale() {
    final curved = CurvedAnimation(
      parent: _controller,
      curve: widget.curve,
      reverseCurve: AppMotion.appleSpringOut,
    );
    _scaleAnimation = Tween<double>(
      begin: 1.0,
      end: widget.scaleDown,
    ).animate(curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.isReduceMotionEnabled(context)) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void didUpdateWidget(covariant PressableScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.duration;
    if (oldWidget.scaleDown != widget.scaleDown ||
        oldWidget.curve != widget.curve) {
      _bindScale();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails _) {
    if (widget.onTap != null && !AppMotion.isReduceMotionEnabled(context)) {
      _controller.forward();
    }
  }

  void _onTapUp(TapUpDetails _) {
    if (widget.onTap != null && !AppMotion.isReduceMotionEnabled(context)) {
      _controller.reverse();
    }
  }

  void _onTapCancel() {
    if (widget.onTap != null && !AppMotion.isReduceMotionEnabled(context)) {
      _controller.reverse();
    }
  }

  void _handleTap() {
    if (widget.enableHaptic) {
      AppHaptics.light();
    }
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    // Giải thuật định tuyến sự kiện chạm hai chế độ:
    // - Khi có onTap: dùng GestureDetector ở chế độ opaque để bắt trọn vùng chạm và kích hoạt callback.
    // - Khi không có onTap: hạ xuống Listener cấp thấp lắng nghe pointer thô để tạo hiệu ứng lún
    //   mà không tranh chấp đấu trường cử chỉ (GestureArena) với các nút bấm bên trong child.
    final disableAnimations = AppMotion.isReduceMotionEnabled(context);
    if (widget.onTap != null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _onTapDown,
        onTapUp: _onTapUp,
        onTapCancel: _onTapCancel,
        onTap: _handleTap,
        child: disableAnimations
            ? widget.child
            : ScaleTransition(
                scale: _scaleAnimation,
                child: widget.child,
              ),
      );
    }

    if (disableAnimations) {
      return widget.child;
    }

    return Listener(
      onPointerDown: (_) => _controller.forward(),
      onPointerUp: (_) => _controller.reverse(),
      onPointerCancel: (_) => _controller.reverse(),
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: widget.child,
      ),
    );
  }
}
