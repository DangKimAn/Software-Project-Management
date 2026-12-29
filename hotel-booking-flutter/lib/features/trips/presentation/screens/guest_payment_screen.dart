import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../app/di/providers.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../core/security/url_security_validator.dart';
import '../../../../shared/widgets/app_error_view.dart';
import '../../../../shared/widgets/app_header.dart';
import '../../../../shared/widgets/app_image.dart';
import '../../../../shared/widgets/app_loading.dart';
import '../../domain/entities/booking.dart';
import '../view_models/trips_view_model.dart';

/// Màn hình xác nhận chi tiết đơn đặt phòng và thanh toán trực tuyến (`/thanh-toan/:bookingId`).
///
/// Chịu trách nhiệm:
/// - Hiển thị đồng hồ đếm ngược thời gian giữ chỗ trực tiếp (`computeRemainingPaymentSeconds`) và khóa nút thanh toán ngay khi hết hạn.
/// - Đóng băng tỷ giá tham chiếu ngoại tệ trong suốt phiên thanh toán (`_frozenCheckoutSnapshot`) nhưng luôn chốt thu bằng VND.
/// - Tái sử dụng phiên thanh toán đang chờ (`_activePaymentSession`) cho cùng phương thức để tránh tạo trùng giao dịch,
///   thẩm định bảo mật URL cổng thanh toán bằng `UrlSecurityValidator.isValidPaymentGatewayUrl` trước khi mở trình duyệt ngoài.
/// - Không bao giờ gán cứng `status=paid` sau khi mở cổng thanh toán; tự động đối soát lại khi ứng dụng trở về tiền cảnh (`resumed`).
class GuestPaymentScreen extends ConsumerStatefulWidget {
  /// Mã định danh đơn đặt phòng cần thực hiện thanh toán.
  final String bookingId;

  /// Hàm mở đường dẫn cổng thanh toán bên ngoài (cho phép tiêm giả lập khi kiểm thử đơn vị).
  final Future<bool> Function(Uri uri)? externalUrlLauncher;

  /// Khởi tạo `GuestPaymentScreen`.
  const GuestPaymentScreen({
    super.key,
    required this.bookingId,
    this.externalUrlLauncher,
  });

  @override
  ConsumerState<GuestPaymentScreen> createState() => _GuestPaymentScreenState();
}

class _GuestPaymentScreenState extends ConsumerState<GuestPaymentScreen>
    with WidgetsBindingObserver {
  String _selectedMethod = 'vnpay'; // 'vnpay'
  // Giải thuật cô lập đồng hồ đếm ngược thanh toán (`ValueNotifier<int>`):
  // Mỗi nhịp 1 giây chỉ cập nhật ô `MM:SS` trong `RepaintBoundary` mà không rebuild toàn màn hình thanh toán;
  // chỉ gọi `setState` đúng 1 lần khi đồng hồ chạm `0` để khóa nút thanh toán.
  final ValueNotifier<int> _remainingSecondsNotifier = ValueNotifier<int>(0);
  int get _remainingSeconds => _remainingSecondsNotifier.value;
  set _remainingSeconds(int value) => _remainingSecondsNotifier.value = value;
  Timer? _countdownTimer;
  String? _initializedForBookingKey;
  bool _isProcessing = false;
  bool _isVerifyingResume = false;
  String? _errorMessage;
  PaymentSessionResult? _activePaymentSession;
  ExchangeRateSnapshot? _frozenCheckoutSnapshot;

  // CONFLICT-RESOLVED: Loại bỏ trạng thái nhập coupon chỉ hiển thị giả ở client sau khi tạo booking vì backend đã khóa cứng booking.totalAmount & booking.discountAmount lúc POST /api/bookings.

  static const List<PaymentMethodAvailability> _defaultMethodAvailability = [
    PaymentMethodAvailability(
      method: 'vnpay',
      label: 'VNPay',
      available: true,
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _remainingSecondsNotifier.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _activePaymentSession != null) {
      _verifyActivePaymentOnResume();
    }
  }

  // Giải thuật đối soát phiên thanh toán khi người dùng quay lại ứng dụng từ trình duyệt cổng thanh toán (`resumed`):
  // Truy vấn song song bản ghi `payment` và `booking` mới nhất, phân giải trạng thái qua `deriveAuthoritativePaymentStatus`
  // rồi chuyển hướng sang màn hình biên lai `/thanh-toan/ket-qua` để hiển thị kết quả xác thực.
  Future<void> _verifyActivePaymentOnResume() async {
    final session = _activePaymentSession;
    if (session == null || _isVerifyingResume || !mounted) return;

    setState(() {
      _isVerifyingResume = true;
      _errorMessage = null;
    });

    try {
      final actions = ref.read(tripsActionsViewModelProvider);
      final verifiedPayment = await actions.getPaymentById(session.paymentId);
      final verifiedBooking = await actions.getBookingById(widget.bookingId);

      if (!mounted) return;
      setState(() => _isVerifyingResume = false);

      final resolvedStatus = _resolveVerifiedStatus(
        payment: verifiedPayment,
        booking: verifiedBooking,
      );

      ref.invalidate(myBookingsProvider);
      ref.invalidate(bookingDetailProvider(widget.bookingId));

      context.go(
        '/thanh-toan/ket-qua?bookingId=${widget.bookingId}&paymentId=${session.paymentId}&method=${session.method}&status=$resolvedStatus&amount=${verifiedPayment?.amount ?? session.amount}',
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isVerifyingResume = false;
        _errorMessage =
            'Chưa xác nhận được giao dịch. Vui lòng kiểm tra kết nối mạng và thử xác minh lại.';
      });
    }
  }

  String _resolveVerifiedStatus({
    PaymentSessionResult? payment,
    Booking? booking,
  }) {
    final resolved = deriveAuthoritativePaymentStatus(
      payment: payment,
      booking: booking,
      initialStatusHint: 'pending',
    );
    return resolved == 'unverified' ? 'pending' : resolved;
  }

  // Giải thuật đồng bộ bộ đếm ngược giữ chỗ trên màn hình thanh toán (`_syncCountdown`):
  // Khi đã có mốc `paymentDeadline` tuyệt đối thì không ghép `remainingPaymentSeconds` vào khóa định danh để tránh reset Timer thừa;
  // khởi chạy `Timer.periodic` mỗi giây cập nhật số giây còn lại từ `booking.computeRemainingPaymentSeconds()`,
  // dừng ngay khi chạm `0` để vô hiệu hóa thao tác gửi thanh toán muộn.
  void _syncCountdown(Booking booking) {
    final bookingKey = booking.paymentDeadline != null
        ? '${booking.id}_${booking.status}_${booking.paymentStatus}_${booking.paymentDeadline!.toIso8601String()}'
        : '${booking.id}_${booking.status}_${booking.paymentStatus}_${booking.remainingPaymentSeconds}';
    if (_initializedForBookingKey == bookingKey) return;
    _initializedForBookingKey = bookingKey;

    _countdownTimer?.cancel();
    _remainingSeconds = booking.computeRemainingPaymentSeconds();

    if (_remainingSeconds <= 0) {
      _remainingSeconds = 0;
      return;
    }

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (booking.paymentDeadline != null) {
        final next = booking.computeRemainingPaymentSeconds();
        if (next <= 0) {
          timer.cancel();
          setState(() => _remainingSeconds = 0);
        } else if (next != _remainingSeconds) {
          _remainingSeconds = next;
        }
      } else {
        if (_remainingSeconds <= 1) {
          timer.cancel();
          setState(() => _remainingSeconds = 0);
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

  // Giải thuật áp dụng hạn mức số tiền theo từng cổng thanh toán (ví dụ MoMo 1.000 - 50.000.000 VND):
  // Đánh dấu tạm không khả dụng cho đơn vượt hạn mức và tạo lý do rõ ràng để người dùng chuyển sang cổng phù hợp.
  List<PaymentMethodAvailability> _resolveMethodsForBookingAmount(
    List<PaymentMethodAvailability> rawMethods,
    int bookingAmountVnd,
  ) {
    return rawMethods.map((methodMeta) {
      if (!methodMeta.available || methodMeta.supportsAmount(bookingAmountVnd)) {
        return methodMeta;
      }

      String limitMessage;
      if (methodMeta.minAmount != null && methodMeta.maxAmount != null) {
        limitMessage =
            '${methodMeta.label} chỉ hỗ trợ đơn từ ${MoneyFormatter.formatVnd(methodMeta.minAmount!)} đến ${MoneyFormatter.formatVnd(methodMeta.maxAmount!)}. Vui lòng chọn phương thức khác.';
      } else if (methodMeta.maxAmount != null) {
        limitMessage =
            '${methodMeta.label} chỉ hỗ trợ đơn tối đa ${MoneyFormatter.formatVnd(methodMeta.maxAmount!)}. Vui lòng chọn phương thức khác.';
      } else {
        limitMessage =
            '${methodMeta.label} yêu cầu giá trị đơn tối thiểu ${MoneyFormatter.formatVnd(methodMeta.minAmount!)}. Vui lòng chọn phương thức khác.';
      }

      return PaymentMethodAvailability(
        method: methodMeta.method,
        label: methodMeta.label,
        available: false,
        missingConfigKeys: methodMeta.missingConfigKeys,
        unavailableReason: limitMessage,
        minAmount: methodMeta.minAmount,
        maxAmount: methodMeta.maxAmount,
      );
    }).toList();
  }

  String _formatDisplayDate(String raw) {
    final trimmed = raw.trim();
    final parts = trimmed.split('-');
    if (parts.length == 3 && parts[0].length == 4) {
      return '${parts[2]}/${parts[1]}/${parts[0]}';
    }
    return trimmed;
  }

  // Giải thuật kiểm tra điều kiện, khởi tạo phiên thanh toán cổng trực tuyến và chuyển hướng an toàn (`_submitPayment`):
  // Bước 1: Chặn gửi nếu đơn đã thanh toán, đã hủy, quá hạn giữ chỗ (`_remainingSeconds <= 0`) hoặc cổng chưa cấu hình.
  // Bước 2: Tái sử dụng `_activePaymentSession` nếu cùng `bookingId` và `method` đang chờ để chống nhân bản phiên giao dịch;
  //         ngược lại gọi `createPayment` tạo phiên mới.
  // Bước 3: Xác thực tên miền URL cổng thanh toán bằng `UrlSecurityValidator.isValidPaymentGatewayUrl`, mở trình duyệt ngoài,
  //         và chuyển sang `/thanh-toan/ket-qua` với trạng thái khởi điểm `'pending'` để chờ máy chủ đối soát thực tế.
  Future<void> _submitPayment(
    Booking booking,
    List<PaymentMethodAvailability> methods,
  ) async {
    if (_isProcessing) return;

    if (booking.isCancelled && !booking.isExpired) {
      setState(() {
        _errorMessage =
            'Đơn đặt phòng đã kết thúc hoặc bị hủy (${booking.statusDisplay}). Không thể tiếp tục thanh toán.';
      });
      return;
    }

    if (booking.isActivePaid) {
      setState(() {
        _errorMessage = 'Đơn đặt phòng này đã được thanh toán.';
      });
      return;
    }

    if (_remainingSeconds <= 0 || booking.isExpired || !booking.canPayNow) {
      setState(() {
        _errorMessage =
            'Thời gian giữ chỗ thanh toán đã hết hạn. Vui lòng tạo lại đơn đặt phòng mới.';
      });
      return;
    }

    final selectedMethodMeta = methods.firstWhere(
      (m) => m.method == _selectedMethod,
      orElse: () => PaymentMethodAvailability(
        method: _selectedMethod,
        label: _selectedMethod.toUpperCase(),
        available: true,
      ),
    );

    if (!selectedMethodMeta.available) {
      setState(() {
        _errorMessage = selectedMethodMeta.unavailableReason ??
            'Phương thức thanh toán này hiện không khả dụng.';
      });
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      // Reuse existing pending session if user already created one for this method and booking
      PaymentSessionResult paymentSession;
      if (_activePaymentSession != null &&
          _activePaymentSession!.bookingId == booking.id &&
          _activePaymentSession!.method == _selectedMethod &&
          _activePaymentSession!.isPending &&
          _activePaymentSession!.paymentUrl != null &&
          _activePaymentSession!.paymentUrl!.isNotEmpty) {
        paymentSession = _activePaymentSession!;
      } else {
        paymentSession =
            await ref.read(tripsActionsViewModelProvider).createPayment(
                  bookingId: booking.id,
                  method: _selectedMethod,
                );
        _activePaymentSession = paymentSession;
      }

      if (!mounted) return;

      final rawUrl = paymentSession.paymentUrl?.trim() ?? '';
      // Giải thuật xử lý phiên đã thanh toán sẵn / đơn 0 VND tự động quyết toán:
      // Nếu máy chủ trả về phiên đã ở trạng thái `paid` và không có `paymentUrl`, chuyển thẳng sang trang biên lai đối soát.
      if (rawUrl.isEmpty && paymentSession.isPaid) {
        setState(() => _isProcessing = false);
        ref.invalidate(myBookingsProvider);
        ref.invalidate(bookingDetailProvider(widget.bookingId));
        final effectiveAmount = paymentSession.amount > 0
            ? paymentSession.amount
            : booking.totalAmount;
        context.go(
          '/thanh-toan/ket-qua?bookingId=${booking.id}&paymentId=${paymentSession.paymentId}&method=${paymentSession.method}&status=pending&amount=$effectiveAmount',
        );
        return;
      }

      final uri = Uri.tryParse(rawUrl);
      final isValidGatewayUrl =
          uri != null && UrlSecurityValidator.isValidPaymentGatewayUrl(rawUrl);

      if (!isValidGatewayUrl) {
        setState(() {
          _isProcessing = false;
          _errorMessage =
              'Không nhận được đường dẫn cổng thanh toán hợp lệ từ máy chủ.';
        });
        return;
      }

      final launcher = widget.externalUrlLauncher ??
          ((Uri target) =>
              launchUrl(target, mode: LaunchMode.externalApplication));
      final launched = await launcher(uri).catchError((_) => false);

      if (!mounted) return;
      setState(() => _isProcessing = false);

      if (!launched) {
        setState(() {
          _errorMessage =
              'Không thể mở cổng thanh toán ngoài trình duyệt. Vui lòng thử lại.';
        });
        return;
      }

      ref.invalidate(myBookingsProvider);
      ref.invalidate(bookingDetailProvider(widget.bookingId));

      // CRITICAL BUG-03 FIX:
      // NEVER set status = 'paid' after launchUrl()!
      // Navigate with the real initial session status ('pending') so PaymentResultScreen
      // verifies the transaction via GET /api/payments/:paymentId and GET /api/bookings/:bookingId.
      final initialStatus = paymentSession.paymentStatus.toLowerCase() == 'paid'
          ? 'pending'
          : paymentSession.paymentStatus.toLowerCase();
      final effectiveAmount = paymentSession.amount > 0
          ? paymentSession.amount
          : booking.totalAmount;

      context.go(
        '/thanh-toan/ket-qua?bookingId=${booking.id}&paymentId=${paymentSession.paymentId}&method=${paymentSession.method}&status=$initialStatus&amount=$effectiveAmount',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<Booking?>>(
      bookingDetailProvider(widget.bookingId),
      (_, next) {
        final booking = next.valueOrNull;
        if (booking != null) {
          _syncCountdown(booking);
        }
      },
    );
    final bookingAsync = ref.watch(bookingDetailProvider(widget.bookingId));
    final methodsAsync = ref.watch(paymentMethodsProvider);
    final liveFormatter = ref.watch(moneyFormatterProvider);
    // Giải thuật cố định tỷ giá phiên thanh toán (FX Session Freeze):
    // Giữ nguyên bản chụp tỷ giá hợp lệ đầu tiên trong suốt phiên checkout để số tiền tham khảo không nhảy loạn,
    // nhưng tự động khôi phục nếu lúc mở màn hình bản chụp chưa kịp tải hoặc đã hết hạn hoàn toàn.
    if ((_frozenCheckoutSnapshot == null ||
            liveFormatter
                .withFrozenSnapshot(_frozenCheckoutSnapshot)
                .isFallingBackToVnd) &&
        liveFormatter.snapshot != null) {
      _frozenCheckoutSnapshot = liveFormatter.snapshot;
    }
    final checkoutFormatter = liveFormatter.withFrozenSnapshot(
      _frozenCheckoutSnapshot,
    );
    final l10n = checkoutFormatter.l10n;
    final showForeignSection = checkoutFormatter.featureEnabled &&
        checkoutFormatter.effectiveCurrency.isForeign;
    // Giải thuật lọc bỏ cổng thanh toán MoMo đang tạm ẩn khỏi danh sách hiển thị trên màn hình thanh toán:
    // Loại bỏ mọi phương thức có `method == 'momo'` kể cả khi nhận từ cache hoặc API cũ, và dự phòng về VNPay nếu danh sách sau lọc rỗng.
    final rawMethods =
        methodsAsync.valueOrNull != null && methodsAsync.valueOrNull!.isNotEmpty
            ? methodsAsync.valueOrNull!
            : _defaultMethodAvailability;
    final visibleMethods = rawMethods
        .where((m) => m.method.trim().toLowerCase() != 'momo')
        .toList();
    final methods = visibleMethods.isNotEmpty
        ? visibleMethods
        : _defaultMethodAvailability;

    // Ensure _selectedMethod points to an available gateway if current selection is unavailable
    final selectedMeta = methods.firstWhere(
      (m) => m.method == _selectedMethod,
      orElse: () => methods.first,
    );
    if (!selectedMeta.available) {
      final firstAvailable = methods.where((m) => m.available).firstOrNull;
      if (firstAvailable != null && firstAvailable.method != _selectedMethod) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            setState(() => _selectedMethod = firstAvailable.method);
          }
        });
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            const AppTopHeader(
              currentPath: '/thanh-toan',
              hidePendingBanner: true,
            ),
            Expanded(
              child: bookingAsync.when(
                loading: () => AppLoading(
                  message: l10n.loadingPaymentInfo,
                ),
                error: (err, _) => AppErrorView(
                  message: err.toString().replaceFirst('Exception: ', ''),
                  onRetry: () =>
                      ref.invalidate(bookingDetailProvider(widget.bookingId)),
                ),
                data: (booking) {
                  if (booking == null) {
                    return AppErrorView(
                      title: l10n.guestPaymentBookingNotFoundTitle,
                      message: l10n.guestPaymentBookingNotFoundMessage,
                    );
                  }

                  // Khởi động đồng bộ đồng hồ một lần sau khung hình đầu tiên nếu dữ liệu đã có sẵn trong cache provider.
                  if (_initializedForBookingKey == null) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) {
                        _syncCountdown(booking);
                      }
                    });
                  }
                  final effectiveMethods = _resolveMethodsForBookingAmount(
                    methods,
                    booking.totalAmount,
                  );
                  final effectiveSelectedMeta = effectiveMethods.firstWhere(
                    (m) => m.method == _selectedMethod,
                    orElse: () => effectiveMethods.first,
                  );
                  if (!effectiveSelectedMeta.available) {
                    final firstAvailable = effectiveMethods
                        .where((m) => m.available)
                        .firstOrNull;
                    if (firstAvailable != null &&
                        firstAvailable.method != _selectedMethod) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          setState(
                            () => _selectedMethod = firstAvailable.method,
                          );
                        }
                      });
                    }
                  }

                  final effStatus = booking.effectiveStatus;
                  final isRefunded = effStatus == 'refunded';
                  final isRefundPending = effStatus == 'refund_pending';
                  final isActivePaid = booking.isActivePaid;
                  final pb = booking.priceBreakdown;
                  final liveRemaining = _initializedForBookingKey == null
                      ? booking.computeRemainingPaymentSeconds()
                      : _remainingSeconds;
                  final isHoldExpired = !isActivePaid &&
                      !booking.isCancelled &&
                      (liveRemaining <= 0 || booking.isExpired);
                  final canSubmit = booking.canPayNow &&
                      !isHoldExpired &&
                      effectiveSelectedMeta.available &&
                      !_isProcessing &&
                      !_isVerifyingResume;

                  // Giải thuật xác định sắc thái biểu ngữ trạng thái đơn thanh toán theo thứ tự ưu tiên chặt:
                  // Xét hoàn tiền (`refunded`/`refund_pending`), hủy/từ chối và hết hạn TRƯỚC `isActivePaid`
                  // để không bao giờ hiển thị xanh "Đã thanh toán thành công" cho đơn đã bị hủy hoặc hoàn tiền.
                  final Color bannerBorderColor = isRefunded
                      ? AppColors.borderSoft
                      : (isRefundPending
                          ? AppColors.warning.withValues(alpha: 0.45)
                          : (booking.isCancelled || isHoldExpired
                              ? AppColors.error.withValues(alpha: 0.35)
                              : (isActivePaid
                                  ? AppColors.success.withValues(alpha: 0.35)
                                  : AppColors.borderSoft)));
                  final IconData bannerIcon = isRefunded
                      ? LucideIcons.check
                      : (isRefundPending
                          ? LucideIcons.refreshCw
                          : (booking.isCancelled || isHoldExpired
                              ? LucideIcons.timerOff
                              : (isActivePaid
                                  ? LucideIcons.circleCheck
                                  : LucideIcons.clock)));
                  final String bannerText = isRefunded
                      ? 'Đơn đặt phòng đã được hoàn tiền (${booking.statusDisplay}).'
                      : (isRefundPending
                          ? 'Đơn đặt phòng đang được xử lý hoàn tiền (${booking.statusDisplay}).'
                          : (booking.isCancelled && !booking.isExpired
                              ? 'Đơn đặt phòng đã bị hủy (${booking.statusDisplay}).'
                              : (isActivePaid
                                  ? 'Đơn đặt phòng đã được thanh toán thành công.'
                                  : (!isHoldExpired
                                      ? 'Hệ thống đang giữ lịch phòng cho bạn. Hoàn tất thanh toán trong:'
                                      : 'Thời gian giữ chỗ đã hết hạn.'))));
                  final showCountdownPill =
                      !isActivePaid && !booking.isCancelled && !isHoldExpired;

                  return SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
                    ),
                    child: Column(
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 920),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 20,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Countdown Lock / Status Banner (Neutral icon, no decorative circle)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.surfaceBase,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: bannerBorderColor,
                                      ),
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Icon(
                                          bannerIcon,
                                          size: 18,
                                          color: AppColors.iconStrong,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            bannerText,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              height: 1.35,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                        ),
                                        if (showCountdownPill) ...[
                                          const SizedBox(width: 10),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                              border: Border.all(
                                                color: AppColors.primary
                                                    .withValues(alpha: 0.25),
                                              ),
                                            ),
                                            child: RepaintBoundary(
                                              child:
                                                  ValueListenableBuilder<int>(
                                                valueListenable:
                                                    _remainingSecondsNotifier,
                                                builder: (_, secs, __) => Text(
                                                  _formatCountdown(secs),
                                                  style: const TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w800,
                                                    color: AppColors.primary,
                                                    fontFeatures: [
                                                      FontFeature
                                                          .tabularFigures(),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 18),

                                  const Text(
                                    'Xác nhận & Thanh toán kỳ nghỉ',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 14),

                                  // Booking Summary Card
                                  Container(
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: AppColors.borderSoft,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              child: SizedBox(
                                                width: 96,
                                                height: 76,
                                                child: AppImage(
                                                  url: booking.coverImageUrl ??
                                                      'assets/images/NDT05929-HDR1.jpg',
                                                  fit: BoxFit.cover,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    booking.propertyName,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 15,
                                                      height: 1.3,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color:
                                                          AppColors.textPrimary,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    'Mã đơn: #${booking.id} • ${booking.statusDisplay}',
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: AppColors
                                                          .textSecondary,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    '${_formatDisplayDate(booking.checkInDate)} → ${_formatDisplayDate(booking.checkOutDate)}',
                                                    style: const TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color:
                                                          AppColors.textPrimary,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    '${booking.nights} đêm • ${booking.guestCount} khách',
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: AppColors
                                                          .textSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        const Padding(
                                          padding: EdgeInsets.symmetric(
                                            vertical: 14,
                                          ),
                                          child: Divider(
                                            height: 1,
                                            color: AppColors.divider,
                                          ),
                                        ),
                                        if (pb != null) ...[
                                          _PaymentDetailRow(
                                            label:
                                                'Tiền phòng (${booking.nights} đêm)',
                                            value: MoneyFormatter.formatVnd(
                                              pb.baseNightsAmount,
                                            ),
                                          ),
                                          if (pb.weekendSurchargeAmount > 0)
                                            _PaymentDetailRow(
                                              label: 'Phụ thu cuối tuần',
                                              value: MoneyFormatter.formatVnd(
                                                pb.weekendSurchargeAmount,
                                              ),
                                            ),
                                          if (pb.surchargeAmount > 0)
                                            _PaymentDetailRow(
                                              label: 'Phụ thu vượt tiêu chuẩn',
                                              value: MoneyFormatter.formatVnd(
                                                pb.surchargeAmount,
                                              ),
                                            ),
                                          if (pb.extraGuestFeeAmount > 0)
                                            _PaymentDetailRow(
                                              label:
                                                  'Phụ thu khách vượt tiêu chuẩn',
                                              value: MoneyFormatter.formatVnd(
                                                pb.extraGuestFeeAmount,
                                              ),
                                            ),
                                          if (pb.cleaningFee > 0)
                                            _PaymentDetailRow(
                                              label: 'Phí vệ sinh',
                                              value: MoneyFormatter.formatVnd(
                                                pb.cleaningFee,
                                              ),
                                            ),
                                          if (pb.serviceFee > 0)
                                            _PaymentDetailRow(
                                              label: 'Phí dịch vụ',
                                              value: MoneyFormatter.formatVnd(
                                                pb.serviceFee,
                                              ),
                                            ),
                                          if (pb.discountAmount > 0 ||
                                              booking.discountAmount > 0)
                                            _PaymentDetailRow(
                                              label: (booking.couponCode ??
                                                              pb.couponCode) !=
                                                          null &&
                                                      (booking.couponCode ??
                                                              pb.couponCode)!
                                                          .trim()
                                                          .isNotEmpty
                                                  ? 'Giảm giá (${(booking.couponCode ?? pb.couponCode)!.trim()})'
                                                  : 'Giảm giá ưu đãi',
                                              value:
                                                  '-${MoneyFormatter.formatVnd(pb.discountAmount > 0 ? pb.discountAmount : booking.discountAmount)}',
                                            ),
                                          const Padding(
                                            padding: EdgeInsets.symmetric(
                                              vertical: 12,
                                            ),
                                            child: Divider(
                                              height: 1,
                                              color: AppColors.divider,
                                            ),
                                          ),
                                        ] else if (booking.discountAmount >
                                            0) ...[
                                          _PaymentDetailRow(
                                            label: booking.couponCode != null &&
                                                    booking.couponCode!
                                                        .trim()
                                                        .isNotEmpty
                                                ? 'Giảm giá (${booking.couponCode!.trim()})'
                                                : 'Giảm giá ưu đãi',
                                            value:
                                                '-${MoneyFormatter.formatVnd(booking.discountAmount)}',
                                          ),
                                          const Padding(
                                            padding: EdgeInsets.symmetric(
                                              vertical: 12,
                                            ),
                                            child: Divider(
                                              height: 1,
                                              color: AppColors.divider,
                                            ),
                                          ),
                                        ],
                                        // Section B — Estimated Foreign Currency Reference (Display-only, frozen during checkout session FX-24)
                                        if (showForeignSection) ...[
                                          Container(
                                            key: const Key(
                                              'checkout_fx_reference_box',
                                            ),
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(12),
                                            margin: const EdgeInsets.only(
                                              bottom: 12,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.surfaceBase,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: AppColors.borderSoft,
                                              ),
                                            ),
                                            child: Builder(
                                              builder: (context) {
                                                if (checkoutFormatter
                                                    .isFallingBackToVnd) {
                                                  return Row(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      const Padding(
                                                        padding:
                                                            EdgeInsets.only(
                                                          top: 2,
                                                        ),
                                                        child: Icon(
                                                          LucideIcons.info,
                                                          size: 16,
                                                          color: AppColors
                                                              .iconMuted,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Expanded(
                                                        child: Text(
                                                          l10n.fxRateUnavailableFallback,
                                                          key: const Key(
                                                            'checkout_fx_fallback_notice',
                                                          ),
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 13,
                                                            height: 1.35,
                                                            color: AppColors
                                                                .textSecondary,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  );
                                                }

                                                final refTotal =
                                                    checkoutFormatter.format(
                                                  booking.totalAmount,
                                                  context: MoneyDisplayContext
                                                      .checkoutReference,
                                                  includeApproximatePrefix:
                                                      false,
                                                );
                                                final snap =
                                                    checkoutFormatter.snapshot;
                                                String? unitRateLine;
                                                if (snap != null) {
                                                  final usdPerVnd =
                                                      double.tryParse(
                                                            snap.usdRateDecimal,
                                                          ) ??
                                                          0;
                                                  final krwPerVnd =
                                                      double.tryParse(
                                                            snap.krwRateDecimal,
                                                          ) ??
                                                          0;
                                                  final updatedVn = snap
                                                      .sourceUpdatedAt
                                                      .toUtc()
                                                      .add(
                                                        const Duration(
                                                          hours: 7,
                                                        ),
                                                      );
                                                  final updatedDate =
                                                      '${updatedVn.day.toString().padLeft(2, '0')}/${updatedVn.month.toString().padLeft(2, '0')}/${updatedVn.year}';
                                                  if (checkoutFormatter
                                                              .effectiveCurrency ==
                                                          AppCurrency.usd &&
                                                      usdPerVnd > 0) {
                                                    final vndPerUsd =
                                                        (1.0 / usdPerVnd)
                                                            .round();
                                                    unitRateLine =
                                                        '1 USD ≈ ${MoneyFormatter.formatVnd(vndPerUsd)} • $updatedDate';
                                                  } else if (checkoutFormatter
                                                              .effectiveCurrency ==
                                                          AppCurrency.krw &&
                                                      krwPerVnd > 0) {
                                                    final vndPer1000Krw =
                                                        (1000.0 / krwPerVnd)
                                                            .round();
                                                    unitRateLine =
                                                        '1,000 KRW ≈ ${MoneyFormatter.formatVnd(vndPer1000Krw)} • $updatedDate';
                                                  }
                                                }

                                                return Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      l10n.fxEstimatedPrice(
                                                        refTotal.formatted,
                                                      ),
                                                      key: const Key(
                                                        'checkout_fx_estimated_amount',
                                                      ),
                                                      style: const TextStyle(
                                                        fontSize: 15,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: AppColors
                                                            .textPrimary,
                                                      ),
                                                    ),
                                                    if (unitRateLine !=
                                                        null) ...[
                                                      const SizedBox(height: 4),
                                                      Text(
                                                        unitRateLine,
                                                        key: const Key(
                                                          'checkout_fx_unit_rate',
                                                        ),
                                                        style: const TextStyle(
                                                          fontSize: 12,
                                                          color: AppColors
                                                              .textSecondary,
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                );
                                              },
                                            ),
                                          ),
                                        ],

                                        // Section C — Official Payable Total in VND (Authoritative gateway charge)
                                        Container(
                                          key: const Key(
                                            'checkout_payable_vnd_box',
                                          ),
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(12),
                                          decoration: BoxDecoration(
                                            color: AppColors.surfaceBase,
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                              color: AppColors.primary
                                                  .withValues(alpha: 0.28),
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Wrap(
                                                spacing: 8,
                                                runSpacing: 4,
                                                alignment:
                                                    WrapAlignment.spaceBetween,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Text(
                                                    l10n.fxTotalPayableVnd(
                                                      MoneyFormatter
                                                          .formatExactVndStatic(
                                                        booking.totalAmount,
                                                        withCode: true,
                                                      ),
                                                    ),
                                                    key: const Key(
                                                      'checkout_payable_vnd_label',
                                                    ),
                                                    style: const TextStyle(
                                                      fontSize: 15,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color:
                                                          AppColors.textPrimary,
                                                    ),
                                                  ),
                                                  Text(
                                                    MoneyFormatter.formatVnd(
                                                      booking.totalAmount,
                                                    ),
                                                    style: const TextStyle(
                                                      fontSize: 19,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: AppColors.primary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 16),

                                  // Giải thuật hiển thị minh bạch ưu đãi sau khi khóa đơn đặt phòng:
                                  // Backend cố định `booking.totalAmount` và `booking.discountAmount` ngay khi `POST /api/bookings`,
                                  // đồng thời `POST /api/payments` luôn thu đúng `booking.totalAmount`.
                                  // CONFLICT-RESOLVED: Loại bỏ ô nhập coupon giả sau bước tạo đơn để số tiền hiển thị luôn khớp 100% với số tiền cổng VNPay/MoMo thu.
                                  if (booking.canPayNow && !isHoldExpired) ...[
                                    Container(
                                      key: const Key(
                                        'checkout_coupon_locked_info_box',
                                      ),
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: AppColors.borderSoft,
                                        ),
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Icon(
                                            (pb != null &&
                                                        pb.discountAmount >
                                                            0) ||
                                                    booking.discountAmount > 0
                                                ? LucideIcons.ticketCheck
                                                : LucideIcons.info,
                                            size: 18,
                                            color: AppColors.iconStrong,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              ((pb != null &&
                                                          pb.discountAmount >
                                                              0) ||
                                                      booking.discountAmount >
                                                          0)
                                                  ? 'Đơn đặt phòng đã áp dụng ưu đãi${(booking.couponCode ?? pb?.couponCode)?.trim().isNotEmpty == true ? " (${(booking.couponCode ?? pb?.couponCode)!.trim()})" : ""} giảm ${MoneyFormatter.formatVnd(pb != null && pb.discountAmount > 0 ? pb.discountAmount : booking.discountAmount)}. Tổng thanh toán ${MoneyFormatter.formatVnd(booking.totalAmount)} đã được cố định cho cổng thanh toán.'
                                                  : 'Mã giảm giá được áp dụng tại bước tạo đặt phòng. Tổng thanh toán gửi sang cổng VNPay được cố định theo đơn đã tạo (${MoneyFormatter.formatVnd(booking.totalAmount)}).',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                height: 1.4,
                                                color: AppColors.textSecondary,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 20),
                                  ],

                                  // Payment Gateway Selector (`vnpay`)
                                  const Text(
                                    'Chọn phương thức thanh toán',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  for (final methodMeta in effectiveMethods) ...[
                                    _GatewayOptionTile(
                                      key: Key(
                                        'gateway_option_${methodMeta.method}',
                                      ),
                                      value: methodMeta.method,
                                      groupValue: _selectedMethod,
                                      available: methodMeta.available,
                                      title: methodMeta.method == 'vnpay'
                                          ? l10n.vnpayGatewayTitle
                                          : methodMeta.label,
                                      subtitle: methodMeta.available
                                          ? (methodMeta.method == 'vnpay'
                                              ? l10n.vnpayGatewaySubtitle
                                              : methodMeta.label)
                                          : (methodMeta.unavailableReason ??
                                              l10n.fxPaymentMethodUnsupported),
                                      onSelected: methodMeta.available
                                          ? (v) => setState(
                                                () => _selectedMethod = v,
                                              )
                                          : null,
                                    ),
                                    const SizedBox(height: 10),
                                  ],

                                  if (_activePaymentSession != null) ...[
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        const Icon(
                                          LucideIcons.refreshCw,
                                          size: 16,
                                          color: AppColors.iconStrong,
                                        ),
                                        const SizedBox(width: 8),
                                        const Expanded(
                                          child: Text(
                                            'Bạn đã mở cổng thanh toán? Kiểm tra kết quả giao dịch từ máy chủ:',
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ),
                                        TextButton(
                                          style: TextButton.styleFrom(
                                            minimumSize: const Size(48, 48),
                                          ),
                                          onPressed: _isVerifyingResume
                                              ? null
                                              : _verifyActivePaymentOnResume,
                                          child: Text(
                                            _isVerifyingResume
                                                ? 'Đang xác minh...'
                                                : 'Kiểm tra trạng thái',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],

                                  if (_errorMessage != null) ...[
                                    const SizedBox(height: 14),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Icon(
                                          LucideIcons.circleAlert,
                                          size: 18,
                                          color: AppColors.iconStrong,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            _errorMessage!,
                                            style: const TextStyle(
                                              color: AppColors.error,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],

                                  const SizedBox(height: 20),
                                  if (isActivePaid ||
                                      isRefunded ||
                                      isRefundPending ||
                                      (booking.isCancelled &&
                                          !booking.isExpired))
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        onPressed: () =>
                                            context.go('/account/trips'),
                                        icon: Icon(
                                          isActivePaid
                                              ? LucideIcons.check
                                              : LucideIcons.arrowLeft,
                                          size: 18,
                                          color: Colors.white,
                                        ),
                                        label: const Text(
                                          'Xem chuyến đi của tôi',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          elevation: 0,
                                          backgroundColor: AppColors.primary,
                                          foregroundColor: Colors.white,
                                          minimumSize:
                                              const Size.fromHeight(52),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 14,
                                          ),
                                        ),
                                      ),
                                    )
                                  else
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        key: const Key(
                                          'checkout_pay_cta_button',
                                        ),
                                        onPressed: canSubmit
                                            ? () => _submitPayment(
                                                  booking,
                                                  effectiveMethods,
                                                )
                                            : null,
                                        icon: const Icon(
                                          LucideIcons.shieldCheck,
                                          size: 18,
                                          color: Colors.white,
                                        ),
                                        label: Text(
                                          _isProcessing
                                              ? l10n
                                                  .guestPaymentConnectingGateway
                                              : (isHoldExpired
                                                  ? 'Đã hết thời gian giữ chỗ'
                                                  : l10n.fxPayButtonVnd(
                                                      MoneyFormatter.formatVnd(
                                                        booking.totalAmount,
                                                      ),
                                                      _selectedMethod
                                                          .toUpperCase(),
                                                    )),
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          elevation: 0,
                                          backgroundColor: AppColors.primary,
                                          foregroundColor: Colors.white,
                                          minimumSize:
                                              const Size.fromHeight(52),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 14,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentDetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _PaymentDetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: textScale >= 1.6
          ? Wrap(
              spacing: 8,
              runSpacing: 2,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _GatewayOptionTile extends StatelessWidget {
  final String value;
  final String groupValue;
  final bool available;
  final String title;
  final String subtitle;
  final ValueChanged<String>? onSelected;

  const _GatewayOptionTile({
    super.key,
    required this.value,
    required this.groupValue,
    this.available = true,
    required this.title,
    required this.subtitle,
    this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final isSelected = available && value == groupValue;
    return InkWell(
      onTap: available && onSelected != null ? () => onSelected!(value) : null,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.borderSoft,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                !available
                    ? LucideIcons.circleOff
                    : (isSelected
                        ? LucideIcons.circleCheck
                        : LucideIcons.circle),
                size: 20,
                color: !available
                    ? AppColors.iconMuted
                    : (isSelected ? AppColors.iconStrong : AppColors.iconMuted),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w600,
                      color: !available
                          ? AppColors.textMuted
                          : AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
