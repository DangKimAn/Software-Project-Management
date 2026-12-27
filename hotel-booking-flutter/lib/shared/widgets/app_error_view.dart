import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/app_radii.dart';
import '../../app/theme/app_spacing.dart';
import '../../app/theme/app_typography.dart';

import 'app_button.dart';

/// Khung hiển thị trạng thái lỗi thân thiện có khả năng tự suy diễn biểu tượng ngữ cảnh
/// (mất mạng, lỗi máy chủ hoặc cảnh báo chung) và cung cấp nút thử lại chuẩn `48dp`.
class AppErrorView extends StatelessWidget {
  /// Tiêu đề tóm tắt sự cố (mặc định `'Đã có lỗi xảy ra'`).
  final String title;

  /// Thông điệp chi tiết giải thích nguyên nhân hoặc hướng xử lý cho người dùng.
  final String message;

  /// Hàm gọi lại để thực hiện tải lại dữ liệu khi người dùng nhấn nút thử lại.
  final VoidCallback? onRetry;

  /// Nhãn hiển thị trên nút thử lại (mặc định `'Thử lại'`).
  final String retryText;

  /// Biểu tượng ghi đè tùy chọn; nếu để `null` sẽ tự động phân loại theo nội dung lỗi.
  final IconData? icon;

  /// Khởi tạo khung thông báo lỗi `AppErrorView`.
  const AppErrorView({
    super.key,
    this.title = 'Đã có lỗi xảy ra',
    required this.message,
    this.onRetry,
    this.retryText = 'Thử lại',
    this.icon,
  });

  /// Suy diễn biểu tượng `LucideIcons` phù hợp với ngữ cảnh lỗi dựa trên từ khóa trong `title` và `message`.
  IconData _resolveContextualIcon() {
    // Giải thuật phân loại biểu tượng ngữ cảnh theo từ khóa lỗi (Contextual Error Icon Heuristic):
    // - Ưu tiên biểu tượng truyền tường minh qua tham số icon.
    // - Nếu chuỗi gộp chữ thường chứa từ khóa kết nối/mạng/wifi/offline -> trả về wifiOff.
    // - Nếu chứa từ khóa máy chủ/timeout hoặc mã trạng thái 5xx -> trả về cloudOff.
    // - Các trường hợp còn lại dùng biểu tượng cảnh báo tổng quát circleAlert.
    if (icon != null) return icon!;
    final haystack = '$title $message'.toLowerCase();
    if (haystack.contains('mạng') ||
        haystack.contains('kết nối') ||
        haystack.contains('internet') ||
        haystack.contains('offline') ||
        haystack.contains('wifi')) {
      return LucideIcons.wifiOff;
    }
    if (haystack.contains('máy chủ') ||
        haystack.contains('server') ||
        haystack.contains('timeout') ||
        haystack.contains('quá thời gian') ||
        haystack.contains('500') ||
        haystack.contains('502') ||
        haystack.contains('503')) {
      return LucideIcons.cloudOff;
    }
    return LucideIcons.circleAlert;
  }

  /// Dựng thẻ thông báo lỗi căn giữa tối đa `344dp` với vùng bao đổ bóng `E1/E2/E3` không bị cắt và bo góc đồng tâm.
  @override
  Widget build(BuildContext context) {
    final resolvedIcon = _resolveContextualIcon();
    // Giải thuật bảo vệ vùng bao đổ bóng (Shadow Envelope E1=16, E2=24, E3=32 từ blur=24, offsetY=8):
    // Giữ padding ngoài >= E2 hai bên (24dp) và >= E3 phía dưới (32dp) để SingleChildScrollView không cắt bóng.
    final env = AppSpacing.shadowEnvelope(blurRadius: 24, offsetY: 8);

    return Center(
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            env.side,
            AppSpacing.s24,
            env.side,
            env.bottom,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 344),
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.s24),
              decoration: BoxDecoration(
                color: const Color(0xFFF8F9FB),
                borderRadius: AppRadii.roundedCard,
                border: Border.all(
                  color: const Color(0xFFE7E9EE),
                  width: 1,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x090F172A),
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: AppSpacing.touchTarget,
                    height: AppSpacing.touchTarget,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: AppRadii.roundedControl,
                      border: Border.all(
                        color: const Color(0xFFE5E7EB),
                        width: 1,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x080F172A),
                          blurRadius: 10,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Icon(
                        resolvedIcon,
                        size: 20,
                        color: AppColors.iconStrong,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: AppTypography.cardTitle,
                  ),
                  const SizedBox(height: AppSpacing.s8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 280),
                    child: Text(
                      message,
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMuted,
                    ),
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(height: AppSpacing.s20),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 176),
                      child: FilledButtonTheme(
                        data: FilledButtonThemeData(
                          style: ButtonStyle(
                            minimumSize: const WidgetStatePropertyAll(
                              Size(
                                AppSpacing.touchTarget,
                                AppSpacing.touchTarget,
                              ),
                            ),
                            padding: const WidgetStatePropertyAll(
                              EdgeInsets.symmetric(
                                horizontal: AppSpacing.s20,
                                vertical: AppSpacing.s12,
                              ),
                            ),
                            shape:
                                const WidgetStatePropertyAll(StadiumBorder()),
                            elevation: const WidgetStatePropertyAll(0),
                            backgroundColor: WidgetStateProperty.resolveWith(
                              (states) => states.contains(WidgetState.disabled)
                                  ? AppColors.surfaceMuted
                                  : const Color(0xFF18181B),
                            ),
                            foregroundColor: WidgetStateProperty.resolveWith(
                              (states) => states.contains(WidgetState.disabled)
                                  ? AppColors.textDisabled
                                  : Colors.white,
                            ),
                            overlayColor: const WidgetStatePropertyAll(
                              Colors.transparent,
                            ),
                            textStyle: WidgetStatePropertyAll(
                              AppTypography.buttonText.copyWith(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        child: AppButton(
                          height: AppSpacing.touchTarget,
                          text: retryText,
                          onPressed: onRetry,
                          icon: const Icon(
                            LucideIcons.rotateCw,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
