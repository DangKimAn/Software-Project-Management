import 'dart:async';
import 'package:flutter/material.dart';

/// Bộ đếm ngược cô lập trong `RepaintBoundary` giúp cập nhật đồng hồ mỗi giây mà KHÔNG rebuild màn hình cha.
///
/// Giải thuật đồng hồ đếm ngược cô lập nhận thức khả kiến (`TickerMode-Aware Isolated Countdown`):
/// 1. Tách toàn bộ trạng thái đếm ngược vào nhánh widget lá nhỏ nhất bọc trong `RepaintBoundary`
///    nên mỗi nhịp 1 giây chỉ vẽ lại duy nhất vùng văn bản `MM:SS` thay vì rebuild hàng nghìn dòng widget cha.
/// 2. Tự động kiểm tra `TickerMode.of(context)` trong `didChangeDependencies()`: khi tab chứa đồng hồ bị ẩn
///    trong `StatefulShellRoute.indexedStack`, `Timer` dừng hoàn toàn (0% CPU nền); khi tab hiện lại,
///    đồng hồ tự đồng bộ lại số giây thực tế từ `computeRemainingSeconds()` và chạy tiếp chính xác.
/// 3. Khi số giây chạm `0`, tự động hủy `Timer` và gọi `onExpired` đúng một lần duy nhất.
class IsolatedCountdownText extends StatefulWidget {
  /// Hàm tính số giây còn lại thực tế tại thời điểm hiện tại.
  final int Function() computeRemainingSeconds;

  /// Hàm định dạng số giây sang chuỗi hiển thị (mặc định `MM:SS`).
  final String Function(int seconds)? formatter;

  /// Hàm dựng giao diện tùy chỉnh theo số giây còn lại; nếu để `null` sẽ hiển thị `Text` mặc định.
  final Widget Function(BuildContext context, int remainingSeconds)? builder;

  /// Kiểu chữ dùng khi hiển thị `Text` mặc định.
  final TextStyle? style;

  /// Callback thông báo đúng một lần khi đồng hồ đếm về `0`.
  final VoidCallback? onExpired;

  /// Khóa nhận diện nguồn đồng hồ để khởi động lại sạch khi đổi đơn đặt phòng hoặc gia hạn mốc thời gian.
  final Object? sourceKey;

  const IsolatedCountdownText({
    super.key,
    required this.computeRemainingSeconds,
    this.formatter,
    this.builder,
    this.style,
    this.onExpired,
    this.sourceKey,
  });

  /// Định dạng chuẩn `MM:SS` có số `0` đệm phía trước.
  static String formatMinutesSeconds(int seconds) {
    final clamped = seconds > 0 ? seconds : 0;
    final mins = (clamped ~/ 60).toString().padLeft(2, '0');
    final secs = (clamped % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  State<IsolatedCountdownText> createState() => _IsolatedCountdownTextState();
}

class _IsolatedCountdownTextState extends State<IsolatedCountdownText> {
  Timer? _timer;
  late int _remainingSeconds;
  bool _expiredNotified = false;
  bool _tickersEnabled = true;

  @override
  void initState() {
    super.initState();
    _remainingSeconds = widget.computeRemainingSeconds().clamp(0, 864000);
    _expiredNotified = _remainingSeconds <= 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    _tickersEnabled = enabled;
    if (enabled) {
      _refreshAndEnsureTimer();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void didUpdateWidget(covariant IsolatedCountdownText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceKey != widget.sourceKey) {
      _expiredNotified = false;
      _refreshAndEnsureTimer();
    }
  }

  void _refreshAndEnsureTimer() {
    final next = widget.computeRemainingSeconds().clamp(0, 864000);
    if (next != _remainingSeconds && mounted) {
      _remainingSeconds = next;
    }
    if (next <= 0) {
      _timer?.cancel();
      _timer = null;
      if (!_expiredNotified) {
        _expiredNotified = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            widget.onExpired?.call();
          }
        });
      }
      return;
    }
    if (!_tickersEnabled || _timer != null) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || !_tickersEnabled) {
        timer.cancel();
        _timer = null;
        return;
      }
      final updated = widget.computeRemainingSeconds().clamp(0, 864000);
      if (updated <= 0) {
        timer.cancel();
        _timer = null;
        setState(() => _remainingSeconds = 0);
        if (!_expiredNotified) {
          _expiredNotified = true;
          widget.onExpired?.call();
        }
      } else if (updated != _remainingSeconds) {
        setState(() => _remainingSeconds = updated);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = widget.builder != null
        ? widget.builder!(context, _remainingSeconds)
        : Text(
            (widget.formatter ?? IsolatedCountdownText.formatMinutesSeconds)(
              _remainingSeconds,
            ),
            style: widget.style,
          );
    return RepaintBoundary(child: content);
  }
}
