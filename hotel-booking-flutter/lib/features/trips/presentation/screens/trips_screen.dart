import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/di/providers.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radii.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
// CONFLICT-RESOLVED: Bổ sung danh mục ngân hàng Việt Nam từ develop để phục vụ biểu mẫu hoàn tiền khi hủy đơn đã thanh toán.
import '../../../../core/constants/vietnam_banks.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../host/domain/host_models.dart';
import '../../../../shared/widgets/app_empty_view.dart';
import '../../../../shared/widgets/app_error_view.dart';
import '../../../../shared/widgets/app_header.dart';
import '../../../../shared/widgets/app_image.dart';
import '../../../../shared/widgets/app_loading.dart';
import '../../../../shared/widgets/isolated_countdown_text.dart';
import '../../../../l10n/l10n.dart';
import '../../../auth/presentation/view_models/auth_notifier.dart';
import '../../domain/entities/booking.dart';
import '../view_models/trips_view_model.dart';

/// Màn hình quản lý danh sách chuyến đi cá nhân của khách hàng (`/account/trips`).
///
/// Phân tách lịch sử đặt phòng thành 3 phân nhóm (`Sắp tới`, `Hoàn tất`, `Đã hủy`), tự động làm mới nền
/// mỗi 60 giây, hiển thị đếm ngược giữ chỗ cho đơn chờ thanh toán, cho phép xem chi tiết bóc tách chi phí,
/// hủy đặt phòng hợp lệ kèm lý do và gửi đánh giá sao sau khi hoàn thành kỳ nghỉ.
class TripsScreen extends ConsumerStatefulWidget {
  /// Khởi tạo `TripsScreen`.
  const TripsScreen({super.key});

  @override
  ConsumerState<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends ConsumerState<TripsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final Set<String> _expandedBookingIds = {};
  Timer? _autoRefreshTimer;
  bool _tickersEnabled = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  // Giải thuật tự động tạm dừng chu kỳ làm mới 60 giây khi tab Chuyến đi bị ẩn trong `IndexedStack`:
  // Dựa vào `TickerMode.of(context)` để chỉ chạy `_autoRefreshTimer` khi người dùng thực sự đang xem màn hình Chuyến đi,
  // triệt tiêu hoàn toàn các lượt gọi API và rebuild nền vô ích khi người dùng đang lướt Trang chủ hoặc Tin nhắn.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    _tickersEnabled = enabled;
    if (enabled && _autoRefreshTimer == null) {
      _autoRefreshTimer = Timer.periodic(const Duration(seconds: 60), (_) {
        if (mounted && _tickersEnabled) {
          ref.invalidate(myBookingsProvider);
        }
      });
    } else if (!enabled && _autoRefreshTimer != null) {
      _autoRefreshTimer?.cancel();
      _autoRefreshTimer = null;
    }
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _handleMessageHost(Booking booking) async {
    if (booking.listingId.isEmpty) return;
    try {
      final convId =
          await ref.read(tripsActionsViewModelProvider).openHostConversation(
                listingId: booking.listingId,
                bookingId: booking.id,
              );
      if (!mounted) return;
      context.go('/tin-nhan?conversationId=$convId');
    } catch (_) {
      if (!mounted) return;
      context.go('/tin-nhan');
    }
  }

  String _formatHoldCountdown(int seconds) {
    final mins = (seconds ~/ 60).toString().padLeft(2, '0');
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  // Giải thuật xác nhận và thực thi hủy đặt phòng từ phía khách hàng (`_handleCancelBooking`):
  // Kiểm tra điều kiện `booking.canCancel`, mở hộp thoại bắt buộc nhập lý do hủy và ủy quyền qua `TripsActionsViewModel.cancelBooking`.
  Future<void> _handleCancelBooking(Booking booking) async {
    if (!booking.canCancel) return;

    final locale = ref.read(localeProvider);
    final isEn = locale.startsWith('en');
    final isKo = locale.startsWith('ko');
    final formatter = ref.read(moneyFormatterProvider);

    final reasonController = TextEditingController();
    final bankNameController = TextEditingController();
    final accountNumberController = TextEditingController();
    final accountNameController = TextEditingController();
    VietnamBank? selectedBank;
    bool hasValidated = false;
    final refundEst = booking.estimatePolicyRefund();
    // Giải thuật yêu cầu thông tin ngân hàng hoàn tiền theo số tiền hoàn thực tế:
    // Chỉ hiển thị và bắt buộc nhập STK khi đơn đã thanh toán VÀ số tiền hoàn dự kiến theo chính sách > 0 VND.
    final needsRefundBankInfo =
        booking.isPaid && refundEst.estimatedRefundVnd > 0;

    String? validateReason() {
      final text = reasonController.text.trim();
      if (text.isEmpty) {
        return isEn
            ? 'Cancellation reason is required'
            : (isKo ? '취소 사유를 입력해주세요' : 'Vui lòng nhập lý do hủy phòng');
      }
      if (text.length < 5) {
        return isEn
            ? 'Reason must be at least 5 characters'
            : (isKo ? '취소 사유는 5자 이상이어야 합니다' : 'Lý do hủy tối thiểu 5 ký tự');
      }
      return null;
    }

    String? validateBank() {
      if (!needsRefundBankInfo) return null;
      if (selectedBank == null && bankNameController.text.trim().isEmpty) {
        return isEn
            ? 'Please select a receiving bank'
            : (isKo ? '입금받을 은행을 선택해주세요' : 'Vui lòng chọn ngân hàng nhận tiền');
      }
      return null;
    }

    String? validateAccountNumber() {
      if (!needsRefundBankInfo) return null;
      final text = accountNumberController.text.trim();
      if (text.isEmpty) {
        return isEn
            ? 'Account number is required'
            : (isKo ? '계좌번호를 입력해주세요' : 'Vui lòng nhập số tài khoản');
      }
      if (!RegExp(r'^\d{6,20}$').hasMatch(text)) {
        return isEn
            ? 'Account number must be 6 to 20 digits'
            : (isKo
                ? '계좌번호는 6~20자리 숫자여야 합니다'
                : 'Số tài khoản phải gồm 6 đến 20 chữ số');
      }
      return null;
    }

    String? validateAccountName() {
      if (!needsRefundBankInfo) return null;
      final text = accountNameController.text.trim();
      if (text.isEmpty) {
        return isEn
            ? 'Account owner name is required'
            : (isKo ? '예금주명을 입력해주세요' : 'Vui lòng nhập tên chủ tài khoản');
      }
      if (RegExp(r'[0-9]').hasMatch(text)) {
        return isEn
            ? 'Name cannot contain numbers'
            : (isKo
                ? '예금주명에 숫자를 포함할 수 없습니다'
                : 'Tên chủ tài khoản không được chứa chữ số');
      }
      if (text.length < 3) {
        return isEn
            ? 'Name must be at least 3 characters'
            : (isKo
                ? '예금주명은 3자 이상이어야 합니다'
                : 'Tên chủ tài khoản tối thiểu 3 ký tự');
      }
      return null;
    }

    bool? shouldCancel;
    try {
      shouldCancel = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (dialogCtx, setModalState) {
            Future<void> openBankPicker() async {
              final picked = await _showBankPickerDialog(
                context,
                currentSelection: selectedBank,
                isEn: isEn,
              );
              if (picked != null) {
                setModalState(() {
                  selectedBank = picked;
                  bankNameController.text =
                      '${picked.shortName} (${picked.code})';
                });
                if (hasValidated) setModalState(() {});
              }
            }

            return AlertDialog(
              title: Text(
                  isEn ? 'Cancel booking' : (isKo ? '예약 취소' : 'Hủy đặt phòng')),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEn
                          ? 'Are you sure you want to cancel your booking at "${booking.propertyName}"?'
                          : (isKo
                              ? '"${booking.propertyName}" 예약을 취소하시겠습니까?'
                              : 'Bạn có chắc chắn muốn hủy đặt phòng tại "${booking.propertyName}"?'),
                      style: AppTypography.body,
                    ),
                    const SizedBox(height: AppSpacing.s16),
                    TextField(
                      controller: reasonController,
                      maxLines: 2,
                      inputFormatters: [
                        LengthLimitingTextInputFormatter(250),
                      ],
                      onChanged: (_) {
                        if (hasValidated) setModalState(() {});
                      },
                      style: const TextStyle(fontSize: 13, height: 1.3),
                      decoration: InputDecoration(
                        labelText: isEn
                            ? 'Cancellation reason (required)'
                            : (isKo ? '취소 사유 (필수)' : 'Lý do hủy (bắt buộc)'),
                        hintText: isEn
                            ? 'Change of personal plans, work schedule...'
                            : (isKo
                                ? '개인 일정 변경...'
                                : 'Thay đổi kế hoạch cá nhân, bận việc...'),
                        isDense: true,
                        errorText: hasValidated ? validateReason() : null,
                        errorMaxLines: 2,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                              color: AppColors.textStrong, width: 1.5),
                        ),
                        errorBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: AppColors.error),
                        ),
                        focusedErrorBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                              color: AppColors.error, width: 1.5),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                    ),
                    if (booking.isPaid) ...[
                      const SizedBox(height: AppSpacing.s16),
                      Builder(
                        builder: (_) {
                          final policyTitle = switch (refundEst.policyKey) {
                            'flexible' => isEn
                                ? 'Flexible policy'
                                : (isKo ? '유연 환불 정책' : 'Chính sách Linh hoạt'),
                            'strict' => isEn
                                ? 'Strict policy'
                                : (isKo
                                    ? '엄격 환불 정책'
                                    : 'Chính sách Nghiêm ngặt'),
                            _ => isEn
                                ? 'Moderate policy'
                                : (isKo ? '보통 환불 정책' : 'Chính sách Trung bình'),
                          };
                          return Container(
                            padding: const EdgeInsets.all(AppSpacing.s12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceBase,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      policyTitle,
                                      style: AppTypography.caption.copyWith(
                                        color: AppColors.textStrong,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '${refundEst.refundPct}%',
                                      style: AppTypography.caption.copyWith(
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Text(
                                      isEn
                                          ? 'Estimated refund:'
                                          : (isKo
                                              ? '환불 예상 금액:'
                                              : 'Số tiền hoàn dự kiến:'),
                                      style: AppTypography.caption.copyWith(
                                        color: AppColors.textMuted,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          formatter.formatExactVnd(
                                            refundEst.estimatedRefundVnd,
                                          ),
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                        if (formatter
                                            .effectiveCurrency.isForeign) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            '≈ ${formatter.format(refundEst.estimatedRefundVnd).formatted}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: AppColors.textMuted,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 8),
                                  child: Divider(
                                      height: 1, color: AppColors.border),
                                ),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      LucideIcons.shieldCheck,
                                      size: 16,
                                      color: AppColors.textStrong,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        needsRefundBankInfo
                                            ? (isEn
                                                ? 'This booking was paid. Please provide your bank details so Admin can review and disburse your refund via Napas 24/7.'
                                                : (isKo
                                                    ? '결제 완료된 예약입니다. 관리자가 검토 후 Napas 24/7로 송금할 수 있도록 계좌 정보를 입력해주세요.'
                                                    : 'Đơn này đã thanh toán. Vui lòng cung cấp số tài khoản ngân hàng để Admin duyệt và hoàn tiền tự động qua Napas 24/7.'))
                                            : (isEn
                                                ? 'Per the cancellation policy, cancelling now is not eligible for a refund.'
                                                : (isKo
                                                    ? '환불 정책에 따라 현재 시점 취소 시 환불 금액이 없습니다.'
                                                    : 'Theo chính sách hủy phòng, hủy tại thời điểm này không phát sinh khoản hoàn tiền.')),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textStrong,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                    if (needsRefundBankInfo) ...[
                      const SizedBox(height: AppSpacing.s12),
                      TextField(
                        controller: bankNameController,
                        readOnly: true,
                        onTap: openBankPicker,
                        decoration: InputDecoration(
                          labelText: isEn
                              ? 'Bank name (required)'
                              : 'Tên ngân hàng (bắt buộc)',
                          hintText: isEn
                              ? 'Select bank (e.g. MB, VCB, Techcombank...)'
                              : 'Chọn ngân hàng (VD: MB, VCB, Techcombank...)',
                          isDense: true,
                          errorText: hasValidated ? validateBank() : null,
                          errorMaxLines: 2,
                          prefixIcon: selectedBank != null
                              ? Padding(
                                  padding: const EdgeInsets.all(8.0),
                                  child: _BankLogoWidget(
                                    bank: selectedBank!,
                                    size: 22,
                                  ),
                                )
                              : const Icon(
                                  LucideIcons.building2,
                                  size: 18,
                                  color: AppColors.textMuted,
                                ),
                          suffixIcon: bankNameController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(LucideIcons.x,
                                      size: 16, color: AppColors.textMuted),
                                  onPressed: () {
                                    setModalState(() {
                                      bankNameController.clear();
                                      selectedBank = null;
                                    });
                                    if (hasValidated) setModalState(() {});
                                  },
                                )
                              : const Icon(
                                  LucideIcons.chevronDown,
                                  size: 18,
                                  color: AppColors.textMuted,
                                ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide:
                                const BorderSide(color: AppColors.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide:
                                const BorderSide(color: AppColors.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                                color: AppColors.textStrong, width: 1.5),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide:
                                const BorderSide(color: AppColors.error),
                          ),
                          focusedErrorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                                color: AppColors.error, width: 1.5),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.s8),
                      TextField(
                        controller: accountNumberController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(20),
                        ],
                        onChanged: (_) {
                          if (hasValidated) setModalState(() {});
                        },
                        decoration: InputDecoration(
                          labelText: isEn
                              ? 'Account number (6 - 20 digits)'
                              : 'Số tài khoản (6 - 20 số)',
                          hintText:
                              isEn ? 'e.g. 190368686868' : 'VD: 190368686868',
                          helperText: isEn
                              ? 'Required: 6 to 20 digits'
                              : 'Bắt buộc: 6 đến 20 chữ số',
                          errorText:
                              hasValidated ? validateAccountNumber() : null,
                          errorMaxLines: 2,
                          isDense: true,
                          prefixIcon: const Icon(
                            LucideIcons.creditCard,
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide:
                                const BorderSide(color: AppColors.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide:
                                const BorderSide(color: AppColors.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                                color: AppColors.textStrong, width: 1.5),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide:
                                const BorderSide(color: AppColors.error),
                          ),
                          focusedErrorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                                color: AppColors.error, width: 1.5),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.s8),
                      TextField(
                        controller: accountNameController,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [
                          FilteringTextInputFormatter.deny(RegExp(r'[0-9]')),
                          TextInputFormatter.withFunction(
                            (oldValue, newValue) => TextEditingValue(
                              text: newValue.text.toUpperCase(),
                              selection: newValue.selection,
                            ),
                          ),
                          LengthLimitingTextInputFormatter(50),
                        ],
                        onChanged: (_) {
                          if (hasValidated) setModalState(() {});
                        },
                        decoration: InputDecoration(
                          labelText: isEn
                              ? 'Account owner name (no numbers)'
                              : 'Tên chủ tài khoản (không chứa số)',
                          hintText:
                              isEn ? 'e.g. NGUYEN VAN A' : 'VD: NGUYEN VAN A',
                          helperText: isEn
                              ? 'Required: Letters only (auto-uppercase)'
                              : 'Bắt buộc: Chỉ chữ cái (tự động in hoa)',
                          errorText:
                              hasValidated ? validateAccountName() : null,
                          errorMaxLines: 2,
                          isDense: true,
                          prefixIcon: const Icon(
                            LucideIcons.user,
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide:
                                const BorderSide(color: AppColors.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide:
                                const BorderSide(color: AppColors.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                                color: AppColors.textStrong, width: 1.5),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide:
                                const BorderSide(color: AppColors.error),
                          ),
                          focusedErrorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                                color: AppColors.error, width: 1.5),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: Text(isEn
                      ? 'Keep booking'
                      : (isKo ? '예약 유지' : 'Giữ đặt phòng')),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: () {
                    setModalState(() {
                      hasValidated = true;
                    });
                    final hasError = validateReason() != null ||
                        validateBank() != null ||
                        validateAccountNumber() != null ||
                        validateAccountName() != null;
                    if (hasError) return;
                    Navigator.of(ctx).pop(true);
                  },
                  child: Text(isEn
                      ? 'Confirm cancellation'
                      : (isKo ? '취소 확인' : 'Xác nhận hủy')),
                ),
              ],
            );
          },
        ),
      );

      if (shouldCancel == true && mounted) {
        try {
          final bankCodePayload = needsRefundBankInfo
              ? (selectedBank?.code ?? bankNameController.text.trim())
              : '';
          final accountNumberPayload =
              needsRefundBankInfo ? accountNumberController.text.trim() : '';
          final accountNamePayload =
              needsRefundBankInfo ? accountNameController.text.trim() : '';
          await ref.read(tripsActionsViewModelProvider).cancelBooking(
                bookingId: booking.id,
                reason: reasonController.text.trim(),
                bankName: bankCodePayload,
                accountNumber: accountNumberPayload,
                accountName: accountNamePayload,
              );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(isEn
                    ? 'Booking cancelled successfully.'
                    : (isKo
                        ? '예약이 성공적으로 취소되었습니다.'
                        : 'Đã hủy đặt phòng thành công.')),
              ),
            );
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isEn
                      ? 'Cannot cancel: ${e.toString().replaceFirst('Exception: ', '')}'
                      : (isKo
                          ? '취소 실패: ${e.toString().replaceFirst('Exception: ', '')}'
                          : 'Không thể hủy: ${e.toString().replaceFirst('Exception: ', '')}'),
                ),
              ),
            );
          }
        }
      }
    } finally {
      reasonController.dispose();
      bankNameController.dispose();
      accountNumberController.dispose();
      accountNameController.dispose();
    }
  }

  // Giải thuật thu thập số sao (`1..5`) và nhận xét thực tế (tối thiểu 5 ký tự) cho chuyến đi đã hoàn tất (`_openReviewModal`).
  Future<void> _openReviewModal(Booking booking) async {
    final locale = ref.read(localeProvider);
    final isEn = locale.startsWith('en');
    final isKo = locale.startsWith('ko');

    final reviewResult = await showDialog<({int rating, String comment})>(
      context: context,
      // CONFLICT-RESOLVED: Dùng _ReviewModalDialog tách biệt có hỗ trợ đa ngôn ngữ từ develop và truyền đủ listingId cho TripsActionsViewModel của HEAD.
      builder: (ctx) => _ReviewModalDialog(
        booking: booking,
        isEn: isEn,
        isKo: isKo,
      ),
    );

    if (reviewResult != null && mounted) {
      try {
        await ref.read(tripsActionsViewModelProvider).submitStayReview(
              bookingId: booking.id,
              listingId: booking.listingId,
              rating: reviewResult.rating,
              comment: reviewResult.comment,
            );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(isEn
                  ? 'Thank you for submitting your review!'
                  : (isKo
                      ? '소중한 후기를 남겨주셔서 감사합니다!'
                      : 'Cảm ơn bạn đã gửi đánh giá kỳ nghỉ!')),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString())),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final user = authState.valueOrNull;
    final locale = ref.watch(localeProvider);
    final isEn = locale.startsWith('en');
    final isKo = locale.startsWith('ko');

    if (user == null) {
      return Scaffold(
        backgroundColor: AppColors.surfaceBase,
        body: Column(
          children: [
            const AppSearchHeader(currentPath: '/account/trips'),
            Expanded(
              child: SafeArea(
                top: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.s24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          LucideIcons.plane,
                          size: 64,
                          color: AppColors.iconStrong,
                        ),
                        const SizedBox(height: AppSpacing.s16),
                        Text(
                          isEn
                              ? 'Log in to view trips'
                              : (isKo
                                  ? '로그인하여 여행 확인'
                                  : 'Đăng nhập để xem chuyến đi'),
                          style: AppTypography.sectionHeading,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.s8),
                        Text(
                          isEn
                              ? 'When logged in, you can track booking status, payment, and manage your stays.'
                              : (isKo
                                  ? '로그인하시면 예약 상태, 결제 내역 확인 및 여행 관리가 가능합니다.'
                                  : 'Khi đăng nhập, bạn có thể theo dõi tình trạng đặt phòng, thanh toán và quản lý kỳ nghỉ của mình.'),
                          style: AppTypography.body
                              .copyWith(color: AppColors.textMuted),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.s24),
                        AppButton(
                          text: isEn
                              ? 'Log in now'
                              : (isKo ? '지금 로그인' : 'Đăng nhập ngay'),
                          onPressed: () => context.push('/dang-nhap'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final bookingsAsync = ref.watch(myBookingsProvider);

    return Scaffold(
      backgroundColor: AppColors.surfaceBase,
      body: Column(
        children: [
          const AppSearchHeader(currentPath: '/account/trips'),
          Material(
            color: AppColors.surfaceBase,
            child: TabBar(
              controller: _tabController,
              labelColor: AppColors.textPrimary,
              unselectedLabelColor: AppColors.textMuted,
              indicatorColor: AppColors.textPrimary,
              indicatorWeight: 2.5,
              labelStyle:
                  AppTypography.caption.copyWith(fontWeight: FontWeight.w700),
              tabs: [
                Tab(text: isEn ? 'Upcoming' : (isKo ? '예정된 여행' : 'Sắp tới')),
                Tab(text: isEn ? 'Completed' : (isKo ? '완료된 여행' : 'Hoàn tất')),
                Tab(text: isEn ? 'Cancelled' : (isKo ? '취소된 예약' : 'Đã hủy')),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.border),
          Expanded(
            child: SafeArea(
              top: false,
              child: bookingsAsync.when(
                loading: () => Center(
                    child: AppLoading(message: context.l10n.loadingTrips)),
                error: (err, _) => Center(
                  child: AppErrorView(
                    message: err.toString().replaceFirst('Exception: ', ''),
                    onRetry: () => ref.invalidate(myBookingsProvider),
                  ),
                ),
                data: (bookings) {
                  final activeBookings = bookings
                      .where((b) => b.isActive)
                      .toList()
                    ..sort((a, b) {
                      final dateA =
                          DateTime.tryParse(a.checkInDate) ?? DateTime(2099);
                      final dateB =
                          DateTime.tryParse(b.checkInDate) ?? DateTime(2099);
                      final cmp = dateA.compareTo(dateB);
                      if (cmp != 0) return cmp;
                      return a.id.compareTo(b.id);
                    });
                  final completedBookings = bookings
                      .where((b) => b.isCompleted)
                      .toList()
                    ..sort((a, b) {
                      final dateA =
                          DateTime.tryParse(a.checkInDate) ?? DateTime(1970);
                      final dateB =
                          DateTime.tryParse(b.checkInDate) ?? DateTime(1970);
                      final cmp = dateB.compareTo(dateA);
                      if (cmp != 0) return cmp;
                      return b.id.compareTo(a.id);
                    });
                  final cancelledBookings = bookings
                      .where((b) => b.isCancelled)
                      .toList()
                    ..sort((a, b) {
                      final dateA =
                          DateTime.tryParse(a.checkInDate) ?? DateTime(1970);
                      final dateB =
                          DateTime.tryParse(b.checkInDate) ?? DateTime(1970);
                      final cmp = dateB.compareTo(dateA);
                      if (cmp != 0) return cmp;
                      return b.id.compareTo(a.id);
                    });

                  return TabBarView(
                    controller: _tabController,
                    children: [
                      _buildBookingList(
                        bookings: activeBookings,
                        emptyTitle: isEn
                            ? 'No upcoming trips'
                            : (isKo
                                ? '예정된 여행이 없습니다'
                                : 'Chưa có chuyến đi sắp tới'),
                        emptyDescription: isEn
                            ? 'You have no upcoming vacations. Explore and book a villa now!'
                            : (isKo
                                ? '예정된 여행이 없습니다. 지금 빌라를 둘러보고 예약해보세요!'
                                : 'Bạn chưa có kỳ nghỉ nào sắp diễn ra. Hãy khám phá và đặt villa ngay!'),
                        locale: locale,
                      ),
                      _buildBookingList(
                        bookings: completedBookings,
                        emptyTitle: isEn
                            ? 'No completed trips'
                            : (isKo
                                ? '완료된 여행이 없습니다'
                                : 'Chưa có kỳ nghỉ đã hoàn tất'),
                        emptyDescription: isEn
                            ? 'Your past trips will be saved here.'
                            : (isKo
                                ? '지난 여행 기록이 여기에 표시됩니다.'
                                : 'Các chuyến đi đã qua sẽ được lưu giữ tại đây.'),
                        locale: locale,
                      ),
                      _buildBookingList(
                        bookings: cancelledBookings,
                        emptyTitle: isEn
                            ? 'No cancelled bookings'
                            : (isKo
                                ? '취소된 예약이 없습니다'
                                : 'Không có đơn đặt đã hủy'),
                        emptyDescription: isEn
                            ? 'No bookings have been cancelled.'
                            : (isKo
                                ? '취소된 내역이 없습니다.'
                                : 'Không có chuyến đi nào bị hủy.'),
                        locale: locale,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookingList({
    required List<Booking> bookings,
    required String emptyTitle,
    required String emptyDescription,
    required String locale,
  }) {
    final isEn = locale.startsWith('en');
    final isKo = locale.startsWith('ko');

    if (bookings.isEmpty) {
      return AppEmptyView(
        title: emptyTitle,
        description: emptyDescription,
        actionText:
            isEn ? 'Explore villas' : (isKo ? '빌라 둘러보기' : 'Khám phá villa'),
        onAction: () => context.go('/'),
      );
    }

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () async => ref.invalidate(myBookingsProvider),
      child: ListView.separated(
        padding: const EdgeInsets.all(AppSpacing.s16),
        itemCount: bookings.length,
        separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.s16),
        itemBuilder: (context, index) {
          final booking = bookings[index];
          return _buildBookingCard(booking, locale);
        },
      ),
    );
  }

  Widget _buildBookingCard(Booking booking, String locale) {
    final isEn = locale.startsWith('en');
    final isKo = locale.startsWith('ko');
    final formatter = ref.watch(moneyFormatterProvider);
    final totalResult = formatter.format(
      booking.totalAmount,
      context: MoneyDisplayContext.breakdown,
    );
    // Giải thuật phân loại màu sắc & biểu tượng huy hiệu trạng thái trên thẻ chuyến đi:
    // Suy xuất trực tiếp từ `booking.effectiveStatus` thay vì `booking.status` thô
    // để `completed`/`checked_out` mang sắc xanh thành công, còn `refunded`/`refund_pending`
    // mang sắc trung tính/hổ phách thông tin thay vì đỏ báo lỗi.
    // CONFLICT-RESOLVED: Tránh hiển thị nhầm huy hiệu đỏ lỗi cho đơn hoàn tiền hoặc hổ phách cho đơn đã trả phòng.
    final effStatus = booking.effectiveStatus;
    final isRefundStatus =
        effStatus == 'refund_pending' || effStatus == 'refunded';
    Color badgeText = const Color(0xFFB45309);
    // CONFLICT-RESOLVED: Giữ biểu tượng badgeIcon theo effectiveStatus của HEAD kết hợp phân màu trạng thái rõ ràng.
    IconData badgeIcon = LucideIcons.clock;
    if (effStatus == 'paid' ||
        effStatus == 'confirmed' ||
        effStatus == 'checked_in' ||
        effStatus == 'checked_out' ||
        effStatus == 'completed') {
      badgeText = const Color(0xFF047857);
      badgeIcon = LucideIcons.circleCheck;
    } else if (effStatus == 'refunded') {
      badgeText = AppColors.textSecondary;
      badgeIcon = LucideIcons.rotateCcw;
    } else if (effStatus == 'refund_pending') {
      badgeText = const Color(0xFFB45309);
      badgeIcon = LucideIcons.refreshCw;
    } else if (booking.isCancelled) {
      badgeText = AppColors.errorRed;
      badgeIcon = LucideIcons.circleX;
    }

    final isExpanded = _expandedBookingIds.contains(booking.id);
    final pb = booking.priceBreakdown;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (booking.listingId.isNotEmpty) {
          context.push('/villa/${booking.listingId}');
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cover image
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: 150,
              width: double.infinity,
              child: AppImage(
                url: booking.coverImageUrl ?? 'assets/images/NDT05929-HDR1.jpg',
                fit: BoxFit.cover,
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        booking.propertyName,
                        style: AppTypography.cardTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      // CONFLICT-RESOLVED: Kết hợp biểu tượng trạng thái badgeIcon của HEAD với nhãn đa ngôn ngữ statusDisplayFor(locale) từ develop.
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Icon(badgeIcon, size: 13, color: badgeText),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              booking.statusDisplayFor(locale),
                              textAlign: TextAlign.right,
                              style: AppTypography.caption.copyWith(
                                color: badgeText,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (booking.address != null && booking.address!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(LucideIcons.mapPin,
                          size: 14, color: AppColors.iconMuted),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          booking.address!,
                          style: AppTypography.caption
                              .copyWith(color: AppColors.textMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: AppSpacing.s12),

                // Responsive Booking details wrap (prevents Row overflow on 320px screens)
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.calendar,
                            size: 16, color: AppColors.iconStrong),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${booking.checkInDate} → ${booking.checkOutDate}',
                            style: AppTypography.body
                                .copyWith(fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                    () {
                      final nightsText = isEn
                          ? '${booking.nights} ${booking.nights == 1 ? "night" : "nights"}'
                          : (isKo
                              ? '${booking.nights}박'
                              : '${booking.nights} đêm');
                      final guestsText = isEn
                          ? '${booking.guestCount} ${booking.guestCount == 1 ? "guest" : "guests"}'
                          : (isKo
                              ? '${booking.guestCount}명'
                              : '${booking.guestCount} khách');
                      return Text(
                        '$nightsText • $guestsText',
                        style: AppTypography.caption
                            .copyWith(color: AppColors.textMuted),
                      );
                    }(),
                  ],
                ),

                if (effStatus == 'pending_payment') ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(
                        LucideIcons.clock,
                        size: 14,
                        color: AppColors.iconStrong,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: IsolatedCountdownText(
                          sourceKey:
                              '${booking.id}_${booking.paymentDeadline?.toIso8601String()}_${booking.remainingPaymentSeconds}',
                          computeRemainingSeconds:
                              booking.computeRemainingPaymentSeconds,
                          onExpired: () {
                            if (mounted) {
                              ref.invalidate(myBookingsProvider);
                            }
                          },
                          builder: (context, secs) {
                            return Text(
                              secs > 0
                                  ? (isEn
                                      ? 'Hold time remaining: ${_formatHoldCountdown(secs)}'
                                      : (isKo
                                          ? '예약 대기 시간: ${_formatHoldCountdown(secs)}'
                                          : 'Giữ chỗ còn: ${_formatHoldCountdown(secs)}'))
                                  : (isEn
                                      ? '15-minute hold time expired'
                                      : (isKo
                                          ? '예약 대기 시간(15분) 만료'
                                          : 'Đã hết thời gian giữ chỗ 15 phút')),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: secs > 0
                                    ? AppColors.textSecondary
                                    : AppColors.error,
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],

                // Expandable Price & Detail Drawer (`TripHistoryCard.tsx` - Flat Minimal)
                if (isExpanded && pb != null) ...[
                  const SizedBox(height: 12),
                  const Divider(height: 1, color: AppColors.divider),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEn
                              ? 'Booking details #${booking.id}'
                              : (isKo
                                  ? '예약 상세 내역 #${booking.id}'
                                  : 'Chi tiết đơn đặt #${booking.id}'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        // CONFLICT-RESOLVED: Sử dụng nhãn đa ngôn ngữ và bộ định dạng đa tiền tệ MoneyDisplayContext.breakdown từ develop.
                        _DetailItemRow(
                          label: isEn
                              ? 'Room rate (${booking.nights} ${booking.nights == 1 ? "night" : "nights"})'
                              : (isKo
                                  ? '숙박 요금 (${booking.nights}박)'
                                  : 'Tiền phòng (${booking.nights} đêm)'),
                          value: formatter
                              .format(
                                pb.baseNightsAmount,
                                context: MoneyDisplayContext.breakdown,
                              )
                              .formatted,
                        ),
                        if (pb.weekendSurchargeAmount > 0)
                          _DetailItemRow(
                            label: isEn
                                ? 'Weekend surcharge'
                                : (isKo ? '주말 할증료' : 'Phụ thu cuối tuần'),
                            value: formatter
                                .format(
                                  pb.weekendSurchargeAmount,
                                  context: MoneyDisplayContext.breakdown,
                                )
                                .formatted,
                          ),
                        if (pb.extraGuestFeeAmount > 0)
                          _DetailItemRow(
                            label: isEn
                                ? 'Extra guest fee'
                                : (isKo ? '추가 인원 요금' : 'Phụ thu khách thêm'),
                            value: formatter
                                .format(
                                  pb.extraGuestFeeAmount,
                                  context: MoneyDisplayContext.breakdown,
                                )
                                .formatted,
                          ),
                        if (pb.surchargeAmount > 0)
                          _DetailItemRow(
                            label: isEn
                                ? 'Standard surcharge'
                                : (isKo ? '고정 추가 요금' : 'Phụ thu cố định'),
                            value: formatter
                                .format(
                                  pb.surchargeAmount,
                                  context: MoneyDisplayContext.breakdown,
                                )
                                .formatted,
                          ),
                        if (pb.cleaningFee > 0)
                          _DetailItemRow(
                            label: isEn
                                ? 'Cleaning fee'
                                : (isKo ? '청소비' : 'Phí vệ sinh'),
                            value: formatter
                                .format(
                                  pb.cleaningFee,
                                  context: MoneyDisplayContext.breakdown,
                                )
                                .formatted,
                          ),
                        if (pb.serviceFee > 0)
                          _DetailItemRow(
                            label: isEn
                                ? 'Service fee'
                                : (isKo ? '서비스 수수료' : 'Phí dịch vụ'),
                            value: formatter
                                .format(
                                  pb.serviceFee,
                                  context: MoneyDisplayContext.breakdown,
                                )
                                .formatted,
                          ),
                        if (pb.discountAmount > 0)
                          _DetailItemRow(
                            label: booking.couponCode != null &&
                                    booking.couponCode!.isNotEmpty
                                ? (isEn
                                    ? 'Discount (${booking.couponCode})'
                                    : (isKo
                                        ? '할인 (${booking.couponCode})'
                                        : 'Giảm giá (${booking.couponCode})'))
                                : (isEn
                                    ? 'Discount'
                                    : (isKo ? '할인' : 'Giảm giá')),
                            value: formatter.formatDiscount(
                              pb.discountAmount,
                              context: MoneyDisplayContext.breakdown,
                            ),
                          ),
                        if (booking.hostName != null &&
                            booking.hostName!.trim().isNotEmpty)
                          _DetailItemRow(
                            label: isEn ? 'Host' : (isKo ? '호스트' : 'Chủ nhà'),
                            value: booking.hostName!.trim(),
                          ),
                        if (booking.hostPhone != null &&
                            booking.hostPhone!.trim().isNotEmpty)
                          _DetailItemRow(
                            label: isEn
                                ? 'Host phone'
                                : (isKo ? '호스트 연락처' : 'Liên hệ chủ nhà'),
                            value: booking.hostPhone!.trim(),
                          ),
                        if (booking.specialRequests != null &&
                            booking.specialRequests!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              isEn
                                  ? 'Note: ${booking.specialRequests}'
                                  : (isKo
                                      ? '요청 사항: ${booking.specialRequests}'
                                      : 'Ghi chú: ${booking.specialRequests}'),
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        if (booking.cancellationReasonDisplayFor(locale) !=
                                null &&
                            booking
                                .cancellationReasonDisplayFor(locale)!
                                .isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              isEn
                                  ? 'Cancellation reason: ${booking.cancellationReasonDisplayFor(locale)}'
                                  : (isKo
                                      ? '취소 사유: ${booking.cancellationReasonDisplayFor(locale)}'
                                      : 'Lý do hủy: ${booking.cancellationReasonDisplayFor(locale)}'),
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],

                const Divider(height: AppSpacing.s24),

                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                        isEn
                            ? 'Total payment'
                            : (isKo ? '총 결제 금액' : 'Tổng thanh toán'),
                        style: AppTypography.caption.copyWith(
                            color: AppColors.textMuted,
                            fontWeight: FontWeight.w400)),
                    const SizedBox(height: 4),
                    // CONFLICT-RESOLVED: Hiển thị tổng tiền định dạng đa tiền tệ từ develop kèm chú thích quy đổi VND bên dưới.
                    Text(totalResult.formatted,
                        style: AppTypography.cardTitle
                            .copyWith(color: AppColors.primary)),
                    if (totalResult.isForeignDisplayed) ...[
                      const SizedBox(height: 2),
                      Text(
                        '${formatter.l10n.fxTotalPayableVnd(formatter.formatExactVnd(booking.totalAmount, withCode: true))} • ${formatter.l10n.fxHistoricalReferenceNote}',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                    if (formatter.effectiveCurrency.isForeign &&
                        isRefundStatus) ...[
                      const SizedBox(height: 2),
                      Text(
                        formatter.l10n.fxRefundInVndNotice,
                        style: AppTypography.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (booking.canPayNow) ...[
                      ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: FilledButton(
                              style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 12),
                                  textStyle: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12))),
                              onPressed: () =>
                                  context.push('/thanh-toan/${booking.id}'),
                              child: Text(
                                  isEn
                                      ? 'Pay now'
                                      : (isKo ? '결제하기' : 'Thanh toán'),
                                  textAlign: TextAlign.center))),
                      const SizedBox(height: 10),
                    ],
                    LayoutBuilder(builder: (context, constraints) {
                      final secondaryStyle = OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textStrong,
                          side: const BorderSide(color: AppColors.borderSoft),
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 12),
                          textStyle: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)));
                      final actions = <Widget>[
                        TextButton(
                            style: TextButton.styleFrom(
                                foregroundColor: AppColors.textStrong,
                                backgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                                surfaceTintColor: Colors.transparent,
                                elevation: 0,
                                side: BorderSide.none,
                                minimumSize: const Size(0, 48),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 12),
                                textStyle: const TextStyle(
                                    fontSize: 14, fontWeight: FontWeight.w600),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12))),
                            onPressed: () => setState(() {
                                  if (isExpanded) {
                                    _expandedBookingIds.remove(booking.id);
                                  } else {
                                    _expandedBookingIds.add(booking.id);
                                  }
                                }),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: Text(
                                    isExpanded
                                        ? (isEn
                                            ? 'Hide details'
                                            : (isKo ? '상세 숨기기' : 'Ẩn chi tiết'))
                                        : (isEn
                                            ? 'Details'
                                            : (isKo ? '상세 정보' : 'Chi tiết')),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  isExpanded
                                      ? LucideIcons.chevronUp
                                      : LucideIcons.chevronDown,
                                  size: 16,
                                  color: AppColors.iconStrong,
                                ),
                              ],
                            )),
                        if (booking.isActive && booking.listingId.isNotEmpty)
                          OutlinedButton.icon(
                            key: ValueKey<String>('message_host_${booking.id}'),
                            style: secondaryStyle,
                            onPressed: () => _handleMessageHost(booking),
                            icon: const Icon(
                              LucideIcons.messageSquare,
                              size: 15,
                              color: AppColors.iconStrong,
                            ),
                            label: Text(
                              isEn
                                  ? 'Message host'
                                  : (isKo ? '호스트 문의' : 'Nhắn tin chủ nhà'),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        if (booking.canCancel)
                          TextButton(
                              style: TextButton.styleFrom(
                                  foregroundColor: AppColors.error,
                                  minimumSize: const Size(0, 48),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 12),
                                  textStyle: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12))),
                              onPressed: () => _handleCancelBooking(booking),
                              child: Text(
                                  isEn
                                      ? 'Cancel booking'
                                      : (isKo ? '예약 취소' : 'Hủy phòng'),
                                  textAlign: TextAlign.center)),
                        if (booking.isCompleted && !booking.hasReview)
                          OutlinedButton(
                              style: secondaryStyle,
                              onPressed: () => _openReviewModal(booking),
                              child: Text(
                                  isEn
                                      ? 'Review'
                                      : (isKo ? '후기 작성' : 'Đánh giá'),
                                  textAlign: TextAlign.center)),
                      ];
                      if (constraints.maxWidth < 280 ||
                          MediaQuery.textScalerOf(context).scale(14) > 21) {
                        return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < actions.length; i++) ...[
                                if (i > 0) const SizedBox(height: 8),
                                actions[i]
                              ]
                            ]);
                      }
                      return Row(children: [
                        for (var i = 0; i < actions.length; i++) ...[
                          if (i > 0) const SizedBox(width: 10),
                          Expanded(child: actions[i])
                        ]
                      ]);
                    }),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailItemRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailItemRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewModalDialog extends StatefulWidget {
  final Booking booking;
  final bool isEn;
  final bool isKo;

  const _ReviewModalDialog({
    required this.booking,
    required this.isEn,
    required this.isKo,
  });

  @override
  State<_ReviewModalDialog> createState() => _ReviewModalDialogState();
}

class _ReviewModalDialogState extends State<_ReviewModalDialog> {
  int _selectedRating = 5;
  late final TextEditingController _commentCtrl;

  @override
  void initState() {
    super.initState();
    _commentCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadii.roundedModal,
      ),
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s24,
        vertical: AppSpacing.s16,
      ),
      titlePadding: const EdgeInsets.fromLTRB(
        AppSpacing.s20,
        AppSpacing.s20,
        AppSpacing.s20,
        AppSpacing.s12,
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s20,
        vertical: AppSpacing.s4,
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        AppSpacing.s20,
        AppSpacing.s8,
        AppSpacing.s20,
        AppSpacing.s16,
      ),
      title: Text(
        widget.isEn
            ? 'Review your stay at ${widget.booking.propertyName}'
            : (widget.isKo
                ? '${widget.booking.propertyName} 숙박 후기 작성'
                : 'Đánh giá kỳ nghỉ tại ${widget.booking.propertyName}'),
        style: AppTypography.cardTitle.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.isEn
                  ? 'Your rating:'
                  : (widget.isKo ? '만족도 평가:' : 'Mức độ hài lòng của bạn:'),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(5, (index) {
                final starVal = index + 1;
                final isSelected = starVal <= _selectedRating;
                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _selectedRating = starVal),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          LucideIcons.star,
                          size: 24,
                          color: isSelected
                              ? const Color(0xFFFFB800)
                              : const Color(0xFFD1D5DB),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$starVal',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w400,
                            color: isSelected
                                ? const Color(0xFFD97706)
                                : AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _commentCtrl,
              minLines: 1,
              maxLines: 5,
              scrollPadding: const EdgeInsets.only(bottom: 60),
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                labelText: widget.isEn
                    ? 'Share your experience *'
                    : (widget.isKo
                        ? '실제 이용 후기를 공유해 주세요 *'
                        : 'Chia sẻ trải nghiệm thực tế của bạn *'),
                labelStyle: const TextStyle(fontSize: 13),
                hintText: widget.isEn
                    ? 'Villa space, swimming pool, host support...'
                    : (widget.isKo
                        ? '숙소 공간, 수영장, 호스트의 응대 등...'
                        : 'Không gian biệt thự, hồ bơi, sự hỗ trợ của chủ nhà...'),
                hintStyle: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(
                    color: AppColors.primary,
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                widget.isEn ? 'Close' : (widget.isKo ? '닫기' : 'Đóng'),
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
              ),
              onPressed: () {
                if (_commentCtrl.text.trim().length < 5) return;
                Navigator.of(context).pop((
                  rating: _selectedRating,
                  comment: _commentCtrl.text.trim(),
                ));
              },
              child: Text(
                widget.isEn
                    ? 'Submit review'
                    : (widget.isKo ? '후기 등록' : 'Gửi đánh giá'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Compact widget that renders a bank logo with high reliability:
/// 1. Tries bundled local asset  (instant, offline)
/// 2. Falls back to VietQR CDN network URL with custom headers
/// 3. Falls back to vector  if unavailable
class _BankLogoWidget extends StatelessWidget {
  final VietnamBank bank;
  final double size;

  const _BankLogoWidget({
    required this.bank,
    this.size = 28,
  });

  @override
  Widget build(BuildContext context) {
    final assetPath = 'assets/images/banks/${bank.code.toLowerCase()}.png';
    return Image.asset(
      assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) {
        if (bank.logo != null && bank.logo!.isNotEmpty) {
          // CONFLICT-RESOLVED: Thay Image.network trực tiếp bằng AppImage theo chuẩn FLUTTER_RULES.md.
          return SizedBox(
            width: size,
            height: size,
            child: AppImage(
              url: bank.logo!,
              fit: BoxFit.contain,
            ),
          );
        }
        return Icon(
          LucideIcons.building2,
          size: size * 0.75,
          color: AppColors.textStrong,
        );
      },
    );
  }
}

/// Displays bank picker as a centered modal Dialog on the root navigator,
/// ensuring it renders directly ON TOP of the Cancel Booking dialog.
Future<VietnamBank?> _showBankPickerDialog(
  BuildContext context, {
  VietnamBank? currentSelection,
  required bool isEn,
}) {
  return showDialog<VietnamBank>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    builder: (modalCtx) => _BankPickerDialog(
      currentSelection: currentSelection,
      isEn: isEn,
    ),
  );
}

class _BankPickerDialog extends StatefulWidget {
  final VietnamBank? currentSelection;
  final bool isEn;

  const _BankPickerDialog({
    this.currentSelection,
    required this.isEn,
  });

  @override
  State<_BankPickerDialog> createState() => _BankPickerDialogState();
}

class _BankPickerDialogState extends State<_BankPickerDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEn = widget.isEn;
    final filteredBanks = kDefaultVietnamBanks.where((b) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return b.code.toLowerCase().contains(q) ||
          b.shortName.toLowerCase().contains(q) ||
          b.name.toLowerCase().contains(q) ||
          (b.bin != null && b.bin!.contains(q));
    }).toList();

    return Dialog(
      backgroundColor: AppColors.surfaceBase,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: 440,
          maxHeight: 560,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      isEn ? 'Select bank' : 'Chọn ngân hàng',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textStrong,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x,
                        size: 20, color: AppColors.textStrong),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: TextField(
                controller: _searchCtrl,
                autofocus: false,
                onChanged: (val) => setState(() => _query = val.trim()),
                decoration: InputDecoration(
                  hintText: isEn
                      ? 'Search bank (e.g. MB, VCB, Techcombank...)'
                      : 'Tìm ngân hàng (VD: MB, VCB, Techcombank...)',
                  hintStyle:
                      const TextStyle(fontSize: 13, color: AppColors.textMuted),
                  prefixIcon: const Icon(LucideIcons.search,
                      size: 18, color: AppColors.textMuted),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(LucideIcons.x,
                              size: 16, color: AppColors.textMuted),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(
                        color: AppColors.textStrong, width: 1.5),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
            ),
            const Divider(height: 1, color: AppColors.border),
            Expanded(
              child: filteredBanks.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(LucideIcons.searchX,
                                size: 36, color: AppColors.textMuted),
                            const SizedBox(height: 10),
                            Text(
                              isEn
                                  ? 'No matching banks found'
                                  : 'Không tìm thấy ngân hàng phù hợp',
                              style: const TextStyle(
                                  fontSize: 14, color: AppColors.textMuted),
                            ),
                            if (_query.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  side:
                                      const BorderSide(color: AppColors.border),
                                ),
                                onPressed: () {
                                  Navigator.of(context).pop(VietnamBank(
                                    code: _query.toUpperCase(),
                                    name: _query,
                                    shortName: _query,
                                  ));
                                },
                                icon: const Icon(LucideIcons.check,
                                    size: 16, color: AppColors.textStrong),
                                label: Text(
                                  isEn ? 'Use "$_query"' : 'Sử dụng "$_query"',
                                  style: const TextStyle(
                                      color: AppColors.textStrong),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : Scrollbar(
                      controller: _scrollController,
                      thumbVisibility: true,
                      child: ListView.separated(
                        controller: _scrollController,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        itemCount: filteredBanks.length,
                        separatorBuilder: (_, __) => const Divider(
                            height: 1, indent: 64, color: AppColors.border),
                        itemBuilder: (ctx, index) {
                          final bank = filteredBanks[index];
                          final isSelected =
                              widget.currentSelection?.code == bank.code;
                          return InkWell(
                            onTap: () => Navigator.of(context).pop(bank),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: AppColors.surfaceBase,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: isSelected
                                            ? AppColors.primary
                                            : AppColors.border,
                                      ),
                                    ),
                                    child:
                                        _BankLogoWidget(bank: bank, size: 28),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${bank.shortName} (${bank.code})',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: isSelected
                                                ? AppColors.primary
                                                : AppColors.textStrong,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          bank.name,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.textMuted,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isSelected)
                                    const Icon(
                                      LucideIcons.check,
                                      size: 18,
                                      color: AppColors.primary,
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
