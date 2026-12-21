import 'dart:ui';
import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radii.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../shared/theme/studio_tokens_base.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Bộ token thiết kế phong cách Studio Minimalist dành riêng cho khung giao diện và màn hình Tổng quan của Host Portal (nền sứ dịu, thanh điều hướng kính mờ, thẻ Bento không viền và thang chữ thanh thoát).
abstract final class HostStudioTokens {
  // ── Surfaces & Frosted Layers ──
  static const Color canvas = Color(0xFFF7F5F0);
  static const Color deepEmerald = Color(0xFF0F3E36);
  static const Color groupSurface = Color(0xFFF7F8FA);
  static const Color groupBorder = Color(0xFFFFFFFF);
  static const Color hairline = Color(0xFFECEEF2);
  static const Color cardSurface = Color(0xFFFFFFFF);
  static const Color softCircle = Color(0xFFF3F4F7);

  static const Color frostedHeaderFill = Color(0xD8F2F4F7);
  static const Color frostedInnerHeaderFill = Color(0xE0FFFFFF);
  static const Color frostedDockFill = Color(0xDCFFFFFF);
  static const Color frostedDockBorder = Color(0xE6FFFFFF);

  // ── Studio Monochrome Ink Palette ──
  static const Color obsidian = Color(0xFF141416);
  static const Color inkPrimary = Color(0xFF141416);
  static const Color inkSecondary = Color(0xFF525866);
  static const Color inkMuted = Color(0xFF7B818F);
  static const Color inkSubtle = Color(0xFF9AA0AC);

  static const Color iconInk = AppColors.iconStrong;
  static const Color iconSecondary = Color(0xFF525866);
  static const Color iconMuted = Color(0xFF858B98);

  // ── Radii & Blur Sigmas (Concentric: R2 = R1 - B - S6 = 28 - 1 - 12 = 15) ──
  static const double groupRadius = StudioTokensBase.groupRadius;
  static const double cardRadius = StudioTokensBase.cardRadius;
  static const double dockRadius = StudioTokensBase.dockRadius;
  static const double pillRadius = StudioTokensBase.pillRadius;

  static const double dockBlurSigma = StudioTokensBase.dockBlurSigma;
  static const double headerBlurSigma = StudioTokensBase.headerBlurSigma;

  // ── Soft Ambient Shadows ──
  static const List<BoxShadow> groupShadow = StudioTokensBase.groupShadow;
  static const List<BoxShadow> cardShadow = StudioTokensBase.cardShadow;
  static const List<BoxShadow> dockShadow = StudioTokensBase.dockShadow;

  // ── Typography (Sleek SF Pro weights — zero chunky w800, explicit line-height >= 1.20) ──
  static const TextStyle headerEyebrow = StudioTokensBase.headerEyebrow;
  static const TextStyle headerTitle = StudioTokensBase.headerTitle;
  static const TextStyle sectionTitle = StudioTokensBase.sectionTitle;

  static const TextStyle kpiValue = TextStyle(
    fontFamily: AppTypography.primaryFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 24,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.6,
    color: inkPrimary,
    height: 1.2,
  );

  static const TextStyle kpiLabel = StudioTokensBase.kpiLabel;
  static const TextStyle cardTitle = StudioTokensBase.cardTitle;
  static const TextStyle bodyRegular = StudioTokensBase.bodyRegular;
  static const TextStyle metaCaption = StudioTokensBase.metaCaption;

  static const TextStyle priceEmphasis = TextStyle(
    fontFamily: AppTypography.primaryFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.35,
    color: inkPrimary,
    height: 1.25,
  );

  static const TextStyle pillText = StudioTokensBase.pillText;
}

/// Lớp nền kính mờ thực sự dùng `BackdropFilter` cho thanh tiêu đề và thanh điều hướng đáy của Host Portal.
class HostFrostedSurface extends StatelessWidget {
  /// Khởi tạo bề mặt kính mờ với độ nhòe `sigma` và màu phủ `fillColor`.
  const HostFrostedSurface({
    super.key,
    required this.child,
    this.sigma = HostStudioTokens.dockBlurSigma,
    this.fillColor = HostStudioTokens.frostedDockFill,
    this.borderRadius = BorderRadius.zero,
    this.border,
    this.boxShadow,
    this.padding,
  });

  final Widget child;
  final double sigma;
  final Color fillColor;
  final BorderRadius borderRadius;
  final BoxBorder? border;
  final List<BoxShadow>? boxShadow;
  final EdgeInsetsGeometry? padding;

  /// Dựng khung kính mờ với `RepaintBoundary` cô lập lớp vẽ và `TileMode.clamp` tối ưu hiệu năng GPU.
  @override
  Widget build(BuildContext context) {
    final effectiveSigma = sigma.clamp(0.0, 12.0);
    return RepaintBoundary(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: boxShadow,
        ),
        child: ClipRRect(
          borderRadius: borderRadius,
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: effectiveSigma,
              sigmaY: effectiveSigma,
              tileMode: TileMode.clamp,
            ),
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                color: fillColor,
                borderRadius: borderRadius,
                border: border,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Khung nhóm thẻ Bento bo góc mềm kèm viền sáng trắng và bóng đổ nhẹ cho từng phân khu trên Host Portal.
class HostStudioGroupCard extends StatelessWidget {
  /// Khởi tạo khung nhóm thẻ Bento với tiêu đề `title` và thành phần phụ `trailing` tùy chọn.
  const HostStudioGroupCard({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.padding = const EdgeInsets.all(AppSpacing.s12),
  });

  final String? title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final Widget child;

  /// Dựng bố cục nhóm thẻ Bento tự động xuống dòng thanh tiêu đề khi màn hình hẹp.
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: HostStudioTokens.groupSurface,
        borderRadius: BorderRadius.circular(HostStudioTokens.groupRadius),
        border: Border.all(
          color: HostStudioTokens.groupBorder,
          width: 1.0,
        ),
        boxShadow: HostStudioTokens.groupShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null || trailing != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s4,
                vertical: AppSpacing.s4,
              ),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: AppSpacing.s12,
                  runSpacing: AppSpacing.s8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (title != null)
                      Text(
                        title!,
                        style: HostStudioTokens.sectionTitle,
                      ),
                    if (trailing != null) trailing!,
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.s12),
          ],
          child,
        ],
      ),
    );
  }
}

/// Thẻ chỉ số KPI Bento nền trắng không viền đi kèm biểu tượng mảnh, nút điều hướng tròn góc phải và giá trị tự động thu phóng chống tràn.
class HostStudioKpiCard extends StatelessWidget {
  /// Khởi tạo thẻ KPI dành cho bảng điều khiển Host.
  const HostStudioKpiCard({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.showIcon = true,
    this.iconBgColor,
    this.iconColor,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData? icon;
  final bool showIcon;
  final Color? iconBgColor;
  final Color? iconColor;
  final VoidCallback? onTap;

  /// Dựng thẻ KPI có bán kính đồng tâm với `HostStudioGroupCard`, hỗ trợ `Semantics` và co chữ `FittedBox`.
  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(HostStudioTokens.cardRadius);
    return Semantics(
      button: onTap != null,
      container: true,
      label: '$label: $value',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Ink(
            padding: const EdgeInsets.all(AppSpacing.s16),
            decoration: BoxDecoration(
              color: HostStudioTokens.cardSurface,
              borderRadius: radius,
              boxShadow: HostStudioTokens.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showIcon && icon != null)
                      Container(
                        width: AppSpacing.s40,
                        height: AppSpacing.s40,
                        decoration: BoxDecoration(
                          color: iconBgColor ?? HostStudioTokens.softCircle,
                          borderRadius: AppRadii.roundedSm,
                        ),
                        child: Center(
                          child: Icon(
                            icon,
                            size: 20,
                            color: iconColor ?? HostStudioTokens.iconInk,
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: AppSpacing.s40),
                    Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(
                        color: Colors.transparent,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Icon(
                          LucideIcons.arrowUpRight,
                          size: 14,
                          color: onTap != null
                              ? HostStudioTokens.iconInk.withValues(alpha: 0.25)
                              : Colors.transparent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s12),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    maxLines: 2,
                    style: HostStudioTokens.kpiValue.copyWith(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.s8),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: HostStudioTokens.kpiLabel.copyWith(
                    color: const Color(0xFF525866),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Nút bấm biểu tượng tròn không viền đảm bảo vùng chạm trợ năng tối thiểu 48x48dp.
class HostStudioCircleButton extends StatelessWidget {
  /// Khởi tạo nút biểu tượng tròn kèm chú thích `tooltip` cho trình đọc màn hình.
  const HostStudioCircleButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.isDark = false,
    this.visualSize = 36,
    this.iconSize = 16,
    this.circleColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool isDark;
  final double visualSize;
  final double iconSize;
  final Color? circleColor;

  /// Dựng nút biểu tượng tròn tách biệt kích thước hiển thị và vùng nhận chạm 48x48dp.
  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final bg = circleColor ??
        (isDark ? HostStudioTokens.obsidian : HostStudioTokens.cardSurface);
    final fg = isDark
        ? Colors.white
        : (disabled ? HostStudioTokens.inkSubtle : HostStudioTokens.iconInk);

    return Semantics(
      button: true,
      enabled: !disabled,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: visualSize,
                height: visualSize,
                decoration: BoxDecoration(
                  color: bg,
                  shape: BoxShape.circle,
                  boxShadow: circleColor == null && !isDark
                      ? HostStudioTokens.cardShadow
                      : null,
                ),
                child: Center(
                  child: Icon(
                    icon,
                    size: iconSize,
                    color: fg,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Huy hiệu tròn hiển thị chữ cái viết tắt tên khách hàng (dùng `Container` + `BoxShape.circle`, không dùng `CircleAvatar`).
class HostStudioInitialsBadge extends StatelessWidget {
  /// Khởi tạo huy hiệu chữ cái viết tắt từ họ tên `name`.
  const HostStudioInitialsBadge({
    super.key,
    required this.name,
    this.size = 36,
  });

  final String name;
  final double size;

  // Giải thuật trích xuất tối đa 2 chữ cái đầu (từ đầu tiên và từ cuối cùng) hỗ trợ an toàn cụm ký tự Unicode tiếng Việt:
  static String _computeInitials(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'KH';
    final parts =
        trimmed.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'KH';
    if (parts.length == 1) {
      final word = parts.first;
      return word.characters.take(2).toString().toUpperCase();
    }
    final first = parts.first.characters.first;
    final last = parts.last.characters.first;
    return '$first$last'.toUpperCase();
  }

  /// Dựng huy hiệu tròn với chữ viết tắt tự thu nhỏ trong khung cố định.
  @override
  Widget build(BuildContext context) {
    // Giải thuật co giãn chữ tự động trong huy hiệu tròn cố định khi phóng chữ 1.3x–2.0x:
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(AppSpacing.s4),
      decoration: const BoxDecoration(
        color: HostStudioTokens.softCircle,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          _computeInitials(name),
          maxLines: 1,
          style: HostStudioTokens.pillText.copyWith(
            fontSize: size * 0.34,
            fontWeight: FontWeight.w500,
            color: HostStudioTokens.inkPrimary,
          ),
        ),
      ),
    );
  }
}
