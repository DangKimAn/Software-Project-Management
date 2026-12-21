import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/app_radii.dart';
import '../../app/theme/app_spacing.dart';
import '../../app/theme/app_typography.dart';
export '../animations/source_animations.dart'
    show AppModal, AppToast, AppToastType;

/// Hộp thoại xác nhận chuẩn của ứng dụng hỗ trợ tự động tắt hiệu ứng khi bật giảm chuyển động,
/// bố cục cân đối và hỗ trợ hai hình thức hiển thị: Hộp thoại căn giữa (Modal) hoặc Ngăn kéo dưới (Action Sheet).
class AppDialog extends StatelessWidget {
  /// Tiêu đề chính của hộp thoại xác nhận.
  final String title;

  /// Nội dung giải thích chi tiết hành động cần người dùng xác nhận.
  final String message;

  /// Nhãn hiển thị trên nút xác nhận chính.
  final String confirmText;

  /// Hàm thực thi khi người dùng nhấn nút xác nhận.
  final VoidCallback onConfirm;

  /// Nhãn tùy chọn cho nút hủy bỏ; nếu `null` hộp thoại chỉ hiển thị một nút xác nhận.
  final String? cancelText;

  /// Hàm xử lý tùy chọn khi nhấn hủy; mặc định đóng hộp thoại và trả về `false`.
  final VoidCallback? onCancel;

  /// Biểu tượng tùy chọn hiển thị tại đỉnh hộp thoại.
  final Widget? icon;

  /// Cờ đánh dấu hành động mang tính hủy hoại/cảnh báo (đổi nút xác nhận sang màu đỏ nguy hiểm).
  final bool isDestructive;

  /// Khởi tạo hộp thoại xác nhận `AppDialog`.
  const AppDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmText,
    required this.onConfirm,
    this.cancelText,
    this.onCancel,
    this.icon,
    this.isDestructive = false,
  });

  /// Hiển thị hộp thoại xác nhận bất đồng bộ (Center Modal) và trả về `true` nếu đồng ý, `false` nếu hủy.
  static Future<bool?> show(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmText,
    String? cancelText,
    Widget? icon,
    bool isDestructive = false,
  }) =>
      showDialog<bool>(
        context: context,
        useSafeArea: true,
        animationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: Duration(milliseconds: 220),
                reverseDuration: Duration(milliseconds: 180)),
        builder: (ctx) => AppDialog(
          title: title,
          message: message,
          confirmText: confirmText,
          onConfirm: () => Navigator.of(ctx).pop(true),
          cancelText: cancelText,
          onCancel: () => Navigator.of(ctx).pop(false),
          icon: icon,
          isDestructive: isDestructive,
        ),
      );

  /// Hiển thị hộp thoại xác nhận dạng Bottom Sheet (Action Sheet vuốt từ dưới lên).
  static Future<bool?> showActionSheet(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmText,
    String? cancelText,
    Widget? icon,
    bool isDestructive = false,
  }) =>
      showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => _AppActionSheet(
          title: title,
          message: message,
          confirmText: confirmText,
          cancelText: cancelText,
          icon: icon,
          isDestructive: isDestructive,
          onConfirm: () => Navigator.of(ctx).pop(true),
          onCancel: () => Navigator.of(ctx).pop(false),
        ),
      );

  /// Dựng `AlertDialog` có khả năng cuộn nội dung và bố cục nút cân đối, chống tràn.
  @override
  Widget build(BuildContext context) {
    // Giải thuật thích ứng bố cục nút hộp thoại theo hệ số phóng chữ (TextScaler):
    // Khi textScale > 1.45, chuyển hai nút hành động từ hàng ngang sang cột dọc co giãn minHeight >= 48dp
    // nhằm tránh cắt chữ khi phóng to, đồng thời giữ vùng chạm chuẩn theo agent/dimensional-drawing (T1 >= 44dp).
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final isStacked = textScale > 1.45;

    final confirmButton = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor:
              isDestructive ? AppColors.error : const Color(0xFF1E293B),
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(
            AppSpacing.touchTarget,
            AppSpacing.touchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s16,
            vertical: AppSpacing.s12,
          ),
          shape: const StadiumBorder(),
        ),
        onPressed: onConfirm,
        child: Text(
          confirmText,
          maxLines: isStacked ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppTypography.buttonText.copyWith(fontSize: 14),
        ),
      ),
    );

    final cancelButton = cancelText == null
        ? null
        : ConstrainedBox(
            constraints:
                const BoxConstraints(minHeight: AppSpacing.touchTarget),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppColors.border),
                minimumSize: const Size(
                  AppSpacing.touchTarget,
                  AppSpacing.touchTarget,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s16,
                  vertical: AppSpacing.s12,
                ),
                shape: const StadiumBorder(),
              ),
              onPressed: onCancel ?? () => Navigator.of(context).pop(false),
              child: Text(
                cancelText!,
                maxLines: isStacked ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppTypography.buttonText.copyWith(
                  fontSize: 14,
                  color: AppColors.textStrong,
                ),
              ),
            ),
          );

    return AlertDialog(
      scrollable: true,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.roundedModal),
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s20,
        vertical: AppSpacing.s24,
      ),
      title: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Container(
              width: AppSpacing.touchTarget,
              height: AppSpacing.touchTarget,
              decoration: BoxDecoration(
                color: isDestructive
                    ? AppColors.errorSoft
                    : AppColors.surfaceMuted,
                shape: BoxShape.circle,
              ),
              child: Center(child: icon),
            ),
            const SizedBox(height: AppSpacing.s12),
          ],
          Text(
            title,
            textAlign: icon != null ? TextAlign.center : TextAlign.start,
            style: AppTypography.titleLarge.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      content: Text(
        message,
        textAlign: icon != null ? TextAlign.center : TextAlign.start,
        style: AppTypography.bodyMuted,
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        AppSpacing.s20,
        0,
        AppSpacing.s20,
        AppSpacing.s20,
      ),
      actions: [
        if (isStacked)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              confirmButton,
              if (cancelButton != null) ...[
                const SizedBox(height: AppSpacing.s8),
                cancelButton,
              ],
            ],
          )
        else
          Row(
            children: [
              if (cancelButton != null) ...[
                Expanded(child: cancelButton),
                const SizedBox(width: AppSpacing.s12),
              ],
              Expanded(child: confirmButton),
            ],
          ),
      ],
    );
  }
}

/// Widget hiển thị Bottom Sheet xác nhận (Action Sheet) theo phong cách hiện đại.
class _AppActionSheet extends StatelessWidget {
  final String title;
  final String message;
  final String confirmText;
  final String? cancelText;
  final Widget? icon;
  final bool isDestructive;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  const _AppActionSheet({
    required this.title,
    required this.message,
    required this.confirmText,
    required this.onConfirm,
    required this.onCancel,
    this.cancelText,
    this.icon,
    this.isDestructive = false,
  });

  @override
  Widget build(BuildContext context) {
    // Giải thuật khống chế trần chiều cao Action Sheet (MH = 88% viewport) và tránh cộng dồn SafeArea hai lần:
    // Chỉ dùng một lớp SafeArea(top: false) duy nhất ở bên trong thay vì cộng thêm MediaQuery.paddingOf.bottom,
    // đồng thời bọc thân thông điệp trong Flexible + SingleChildScrollView để giữ Header và nút CTA cố định chống tràn.
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.88;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxSheetHeight),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.surfaceBase,
          borderRadius: AppRadii.roundedBottomSheet,
          boxShadow: [
            BoxShadow(
              color: Color(0x1F000000),
              blurRadius: 24,
              offset: Offset(0, -6),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s20,
          AppSpacing.s12,
          AppSpacing.s20,
          AppSpacing.s20,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Thanh gạt vuốt xuống (Drag Handle) theo lưới 4dp
                Center(
                  child: Container(
                    width: AppSpacing.s40,
                    height: AppSpacing.s4,
                    decoration: const BoxDecoration(
                      color: AppColors.border,
                      borderRadius: AppRadii.roundedPill,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.s16),
                // Hàng tiêu đề với Icon và nút đóng chuẩn vùng chạm 48x48dp
                Row(
                  children: [
                    if (icon != null) ...[
                      Container(
                        width: AppSpacing.s40,
                        height: AppSpacing.s40,
                        decoration: BoxDecoration(
                          color: isDestructive
                              ? AppColors.errorSoft
                              : AppColors.surfaceMuted,
                          shape: BoxShape.circle,
                        ),
                        child: Center(child: icon),
                      ),
                      const SizedBox(width: AppSpacing.s12),
                    ],
                    Expanded(
                      child: Text(
                        title,
                        style: AppTypography.cardTitle.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: onCancel,
                      icon: const Icon(
                        LucideIcons.x,
                        size: 20,
                        color: AppColors.iconMuted,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.touchTarget,
                        minHeight: AppSpacing.touchTarget,
                      ),
                      splashRadius: 24,
                      tooltip: 'Đóng',
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s12),
                const Divider(height: 1, color: AppColors.borderSoft),
                const SizedBox(height: AppSpacing.s16),
                // Dòng thông điệp xác nhận
                Text(
                  message,
                  style: AppTypography.bodyMuted,
                ),
                const SizedBox(height: AppSpacing.s24),
                // Nút xác nhận chính co giãn tối thiểu 48dp (chống cắt chữ khi phóng to)
                ConstrainedBox(
                  constraints:
                      const BoxConstraints(minHeight: AppSpacing.touchTarget),
                  child: ElevatedButton(
                    key: const Key('logout_confirm_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isDestructive
                          ? AppColors.error
                          : const Color(0xFF1E293B),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      minimumSize: const Size(
                        AppSpacing.touchTarget,
                        AppSpacing.touchTarget,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s20,
                        vertical: AppSpacing.s12,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: onConfirm,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (isDestructive) ...[
                          const Icon(LucideIcons.logOut, size: 18),
                          const SizedBox(width: AppSpacing.s8),
                        ],
                        Flexible(
                          child: Text(
                            confirmText,
                            textAlign: TextAlign.center,
                            style: AppTypography.buttonText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (cancelText != null) ...[
                  const SizedBox(height: AppSpacing.s12),
                  // Nút hủy bỏ phụ co giãn tối thiểu 48dp
                  ConstrainedBox(
                    constraints:
                        const BoxConstraints(minHeight: AppSpacing.touchTarget),
                    child: TextButton(
                      key: const Key('logout_cancel_btn'),
                      style: TextButton.styleFrom(
                        backgroundColor: AppColors.surfaceMuted,
                        foregroundColor: AppColors.textStrong,
                        elevation: 0,
                        minimumSize: const Size(
                          AppSpacing.touchTarget,
                          AppSpacing.touchTarget,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s20,
                          vertical: AppSpacing.s12,
                        ),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: onCancel,
                      child: Text(
                        cancelText!,
                        textAlign: TextAlign.center,
                        style: AppTypography.buttonText.copyWith(
                          color: AppColors.textStrong,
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
    );
  }
}
