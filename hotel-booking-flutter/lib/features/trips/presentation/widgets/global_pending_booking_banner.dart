import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/router/app_router.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../domain/entities/booking.dart';
import '../view_models/trips_view_model.dart';

/// Khung bọc toàn cục quanh cây điều hướng ứng dụng nhằm ghim biểu ngữ nhắc thanh toán ở đỉnh màn hình
/// bất cứ khi nào người dùng đăng nhập đang có đơn giữ chỗ chờ thanh toán còn hiệu lực.
///
/// Tự động ẩn biểu ngữ khi người dùng đang đứng trực tiếp tại màn hình thanh toán của chính đơn đó
/// (`/thanh-toan/:id`) hoặc màn hình kết quả thanh toán (`/thanh-toan/ket-qua`).
class GlobalPendingBookingWrapper extends ConsumerWidget {
  /// Cây giao diện con được bọc bên dưới biểu ngữ giữ chỗ.
  final Widget child;

  /// Khởi tạo `GlobalPendingBookingWrapper`.
  const GlobalPendingBookingWrapper({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeBooking = ref.watch(activePendingBookingProvider);
    final router = ref.watch(appRouterProvider);

    String currentPath = '/';
    try {
      final configPath = router.routerDelegate.currentConfiguration.uri.path;
      if (configPath.isNotEmpty && configPath != '/') {
        currentPath = configPath;
      } else {
        currentPath = router.routeInformationProvider.value.uri.path;
      }
    } catch (_) {
      try {
        currentPath = router.routeInformationProvider.value.uri.path;
      } catch (_) {}
    }

    final isExcludedPath = activeBooking != null &&
        (currentPath == '/thanh-toan/${activeBooking.id}' ||
            currentPath == '/thanh-toan/ket-qua');

    final showBanner = activeBooking != null && !isExcludedPath;

    if (!showBanner) {
      return child;
    }

    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        bottom: false,
        left: false,
        right: false,
        child: Column(
          children: [
            GlobalPendingBookingBanner(booking: activeBooking),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

/// Biểu ngữ giữ chỗ chờ thanh toán đặt ngay bên dưới thanh tiêu đề (`AppTopHeader` hoặc `AppBar`)
/// khi khách hàng có đơn đặt phòng đang đếm ngược thời gian thanh toán.
class GlobalPendingBookingHeaderBanner extends ConsumerWidget {
  /// Khoảng đệm lề tùy chỉnh bao quanh biểu ngữ.
  final EdgeInsetsGeometry? margin;

  /// Khởi tạo `GlobalPendingBookingHeaderBanner`.
  const GlobalPendingBookingHeaderBanner({
    super.key,
    this.margin,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeBooking = ref.watch(activePendingBookingProvider);
    if (activeBooking == null) {
      return const SizedBox.shrink();
    }

    final router = ref.watch(appRouterProvider);
    String currentPath = '/';
    try {
      final configPath = router.routerDelegate.currentConfiguration.uri.path;
      if (configPath.isNotEmpty && configPath != '/') {
        currentPath = configPath;
      } else {
        currentPath = router.routeInformationProvider.value.uri.path;
      }
    } catch (_) {
      try {
        currentPath = router.routeInformationProvider.value.uri.path;
      } catch (_) {}
    }

    if (currentPath.contains('/thanh-toan') || currentPath.contains('/pay')) {
      return const SizedBox.shrink();
    }

    return GlobalPendingBookingBanner(
      booking: activeBooking,
      margin: margin,
    );
  }
}

/// Thành phần biểu ngữ đếm ngược thời gian giữ chỗ trực tiếp (`MM:SS`) theo hệ thống thiết kế,
/// cho phép chạm để điều hướng thẳng tới màn hình hoàn tất thanh toán của đơn `booking`.
class GlobalPendingBookingBanner extends ConsumerStatefulWidget {
  /// Đơn đặt phòng đang giữ chỗ chờ thanh toán cần hiển thị bộ đếm ngược.
  final Booking booking;

  /// Khoảng lề ngoài tùy chỉnh của thẻ biểu ngữ.
  final EdgeInsetsGeometry? margin;

  /// Khởi tạo `GlobalPendingBookingBanner`.
  const GlobalPendingBookingBanner({
    super.key,
    required this.booking,
    this.margin,
  });

  @override
  ConsumerState<GlobalPendingBookingBanner> createState() =>
      _GlobalPendingBookingBannerState();
}

class _GlobalPendingBookingBannerState
    extends ConsumerState<GlobalPendingBookingBanner> {
  Timer? _countdownTimer;
  // Giải thuật cô lập đồng hồ đếm ngược biểu ngữ toàn cục (`ValueNotifier<int>` + `TickerMode`):
  // Chỉ rebuild duy nhất nhãn thời gian `MM:SS` bên trong `RepaintBoundary` và tự tạm dừng khi tab ẩn trong `IndexedStack`.
  final ValueNotifier<int> _remainingSecondsNotifier = ValueNotifier<int>(0);
  int get _remainingSeconds => _remainingSecondsNotifier.value;
  set _remainingSeconds(int value) => _remainingSecondsNotifier.value = value;
  String? _initializedBookingKey;
  String? _invalidatedBookingId;
  bool _tickersEnabled = true;

  @override
  void initState() {
    super.initState();
    _syncCountdown();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    _tickersEnabled = enabled;
    if (!enabled) {
      _countdownTimer?.cancel();
      _countdownTimer = null;
    } else if (_countdownTimer == null && _remainingSeconds > 0) {
      _initializedBookingKey = null;
      _syncCountdown();
    }
  }

  @override
  void didUpdateWidget(covariant GlobalPendingBookingBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.booking.id != widget.booking.id ||
        oldWidget.booking.paymentDeadline != widget.booking.paymentDeadline ||
        oldWidget.booking.remainingPaymentSeconds !=
            widget.booking.remainingPaymentSeconds) {
      _syncCountdown();
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _remainingSecondsNotifier.dispose();
    super.dispose();
  }

  void _invalidateOnceForExpiredBooking() {
    if (_invalidatedBookingId == widget.booking.id) return;
    _invalidatedBookingId = widget.booking.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.invalidate(myBookingsProvider);
      }
    });
  }

  // Giải thuật đồng bộ đồng hồ đếm ngược giữ chỗ toàn cục (`_syncCountdown`):
  // Khóa theo tổ hợp `(id, paymentDeadline)` khi đã có mốc tuyệt đối (tránh reset bộ đếm khi provider trả lại cùng đơn);
  // ngay khi chạm mốc `0`, ẩn biểu ngữ cục bộ tức thì và chỉ gọi `ref.invalidate(myBookingsProvider)` tối đa 1 lần cho mỗi `booking.id`
  // để triệt tiêu vòng lặp làm mới vô tận nếu đồng hồ máy lệch so với máy chủ.
  void _syncCountdown() {
    final bookingKey = widget.booking.paymentDeadline != null
        ? '${widget.booking.id}_${widget.booking.paymentDeadline!.toIso8601String()}'
        : '${widget.booking.id}_${widget.booking.remainingPaymentSeconds}';
    if (_initializedBookingKey == bookingKey) return;
    _initializedBookingKey = bookingKey;

    _countdownTimer?.cancel();
    _countdownTimer = null;
    _remainingSeconds = widget.booking.computeRemainingPaymentSeconds();

    if (_remainingSeconds <= 0) {
      _remainingSeconds = 0;
      _invalidateOnceForExpiredBooking();
      return;
    }
    if (!_tickersEnabled) return;

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || !_tickersEnabled) {
        timer.cancel();
        _countdownTimer = null;
        return;
      }
      if (widget.booking.paymentDeadline != null) {
        final next = widget.booking.computeRemainingPaymentSeconds();
        if (next <= 0) {
          timer.cancel();
          _countdownTimer = null;
          _remainingSeconds = 0;
          _invalidateOnceForExpiredBooking();
        } else if (next != _remainingSeconds) {
          _remainingSeconds = next;
        }
      } else {
        if (_remainingSeconds <= 1) {
          timer.cancel();
          _countdownTimer = null;
          _remainingSeconds = 0;
          _invalidateOnceForExpiredBooking();
        } else {
          _remainingSeconds = _remainingSeconds - 1;
        }
      }
    });
  }

  String _formatCountdown(int seconds) {
    final clamped = seconds > 0 ? seconds : 0;
    final m = (clamped ~/ 60).toString().padLeft(2, '0');
    final s = (clamped % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _navigateToPayment() {
    final router = ref.read(appRouterProvider);
    final currentPath = router.routerDelegate.currentConfiguration.uri.path;
    final targetPath = '/thanh-toan/${widget.booking.id}';
    if (currentPath != targetPath) {
      router.push(targetPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: _remainingSecondsNotifier,
      builder: (context, secs, _) {
        if (secs <= 0) {
          return const SizedBox.shrink();
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Container(
              margin: widget.margin ?? const EdgeInsets.fromLTRB(16, 6, 16, 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.borderSoft,
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: _navigateToPayment,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,
                      vertical: AppSpacing.s12,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Left: Countdown timer (đồng hồ, chữ đen, căn giữa theo chiều dài/chiều cao của banner)
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 85),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: RepaintBoundary(
                              child: Text(
                                _formatCountdown(secs),
                                style: AppTypography.bodyMedium.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                  height: 1.25,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Center: Tên villa (căn giữa cho phù hợp)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.s8,
                            ),
                            child: Text(
                              widget.booking.propertyName,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.titleSmall.copyWith(
                                color: AppColors.textPrimary,
                                height: 1.25,
                              ),
                            ),
                          ),
                        ),

                        // Right: Chỉ giữ nút Thanh toán (hình oval, vùng chạm >= 44dp)
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 88),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton(
                              onPressed: _navigateToPayment,
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.s16,
                                  vertical: AppSpacing.s8,
                                ),
                                minimumSize:
                                    const Size(88, AppSpacing.touchMin),
                                textStyle: AppTypography.labelMedium.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                              child: const Text('Thanh toán'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
