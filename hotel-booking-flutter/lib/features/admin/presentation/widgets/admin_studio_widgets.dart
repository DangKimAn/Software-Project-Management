import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:hotel_booking_flutter/app/theme/app_radii.dart';
import 'package:hotel_booking_flutter/app/theme/app_spacing.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/theme/admin_studio_tokens.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_image.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Thanh nền kính mờ sử dụng `BackdropFilter` thực tế dành riêng cho thanh tiêu đề trên cùng và thanh điều hướng dưới đáy của cổng Quản trị.
class AdminFrostedSurface extends StatelessWidget {
  /// Khởi tạo bề mặt kính mờ quản trị với độ làm mờ `sigma` và màu nền `fillColor`.
  const AdminFrostedSurface({
    super.key,
    required this.child,
    this.sigma = AdminStudioTokens.dockBlurSigma,
    this.fillColor = AdminStudioTokens.frostedDockFill,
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

/// Khung nhóm thẻ Bento bo góc lớn dùng để bao bọc từng phân khu dữ liệu trên cổng Quản trị.
class AdminStudioGroupCard extends StatelessWidget {
  /// Khởi tạo khung nhóm thẻ quản trị với tiêu đề `title` và thành phần phụ `trailing`.
  const AdminStudioGroupCard({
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

  /// Dựng khung nhóm thẻ Bento kèm thanh tiêu đề tự động xuống dòng khi không đủ chiều ngang.
  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;
    return Container(
      width: double.infinity,
      padding: isDesktop ? const EdgeInsets.all(AppSpacing.s16) : padding,
      decoration: BoxDecoration(
        color: isDesktop ? Colors.white : AdminStudioTokens.groupSurface,
        borderRadius: BorderRadius.circular(
          isDesktop
              ? AdminStudioTokens.bentoCardRadius
              : AdminStudioTokens.groupRadius,
        ),
        border: Border.all(
          color: isDesktop
              ? AdminStudioTokens.bentoCardBorder
              : AdminStudioTokens.groupBorder,
          width: 1.0,
        ),
        boxShadow: isDesktop
            ? AdminStudioTokens.bentoCardShadow
            : AdminStudioTokens.groupShadow,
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
                        style: AdminStudioTokens.sectionTitle,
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

/// Thẻ Bento trắng phẳng đồng bộ phong cách Host Bento Studio (viền mảnh `#ECEEF2`, không blur).
class AdminBentoCard extends StatelessWidget {
  const AdminBentoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.borderRadius = AdminStudioTokens.bentoCardRadius,
    this.backgroundColor = Colors.white,
    this.borderColor = AdminStudioTokens.bentoCardBorder,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color backgroundColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor, width: 1),
        boxShadow: AdminStudioTokens.bentoCardShadow,
      ),
      child: child,
    );
  }
}

/// Huy hiệu trạng thái/vai trò nền đặc sắc nét, chữ trắng, không dấu chấm và không blur.
class AdminSolidBadge extends StatelessWidget {
  const AdminSolidBadge({
    super.key,
    required this.label,
    required this.backgroundColor,
    this.foregroundColor = Colors.white,
    this.minWidth = 96,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.s12,
      vertical: AppSpacing.s4,
    ),
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final double minWidth;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: minWidth),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Padding(
          padding: padding,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AdminStudioTokens.pillText.copyWith(
                    fontWeight: FontWeight.w700,
                    color: foregroundColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Thẻ con nền trắng bo góc nằm bên trong `AdminStudioGroupCard`, hỗ trợ trạng thái đang chọn hoặc cảnh báo.
class AdminStudioInnerCard extends StatelessWidget {
  /// Khởi tạo thẻ con quản trị với cờ `selected` và `warningHighlight` tùy chọn.
  const AdminStudioInnerCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.s16),
    this.margin,
    this.selected = false,
    this.warningHighlight = false,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final bool selected;
  final bool warningHighlight;
  final VoidCallback? onTap;

  /// Dựng thẻ con có bán kính đồng tâm theo khung cha (`11dp` trên Desktop Bento, `15dp` trên Mobile Group) và hiệu ứng nhấn `InkWell`.
  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;
    final radius = BorderRadius.circular(
      isDesktop
          ? AdminStudioTokens.bentoInnerRadius
          : AdminStudioTokens.cardRadius,
    );
    final content = Container(
      width: double.infinity,
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: AdminStudioTokens.cardSurface,
        borderRadius: radius,
        border: selected
            ? Border.all(color: AdminStudioTokens.obsidian, width: 1.2)
            : warningHighlight
                ? Border.all(color: AdminStudioTokens.warningInk, width: 1.0)
                : null,
        boxShadow: AdminStudioTokens.cardShadow,
      ),
      child: child,
    );

    if (onTap == null) return content;

    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Container(
            width: double.infinity,
            padding: padding,
            decoration: BoxDecoration(
              color: AdminStudioTokens.cardSurface,
              borderRadius: radius,
              border: selected
                  ? Border.all(color: AdminStudioTokens.obsidian, width: 1.2)
                  : warningHighlight
                      ? Border.all(
                          color: AdminStudioTokens.warningInk,
                          width: 1.0,
                        )
                      : null,
              boxShadow: AdminStudioTokens.cardShadow,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Thẻ chỉ số KPI Bento 2 cột trên bảng điều khiển Quản trị với biểu tượng mảnh, huy hiệu điều hướng tròn và giá trị co giãn chống tràn.
class AdminStudioKpiCard extends StatelessWidget {
  /// Khởi tạo thẻ chỉ số KPI quản trị.
  const AdminStudioKpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.subtitle,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? subtitle;
  final VoidCallback? onTap;

  /// Dựng thẻ chỉ số KPI kèm chú thích phụ `subtitle` nếu có.
  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AdminStudioTokens.cardRadius);
    return Semantics(
      button: onTap != null,
      container: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Ink(
            padding: const EdgeInsets.all(AppSpacing.s16),
            decoration: BoxDecoration(
              color: AdminStudioTokens.cardSurface,
              borderRadius: radius,
              boxShadow: AdminStudioTokens.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(
                      icon,
                      size: 16,
                      color: AdminStudioTokens.iconMuted,
                    ),
                    Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: AdminStudioTokens.softCircle,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Icon(
                          LucideIcons.arrowUpRight,
                          size: 14,
                          color: onTap != null
                              ? AdminStudioTokens.iconInk
                              : AdminStudioTokens.iconMuted,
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
                    maxLines: 1,
                    style: AdminStudioTokens.kpiValue,
                  ),
                ),
                const SizedBox(height: AppSpacing.s8),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AdminStudioTokens.kpiLabel,
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.s4),
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AdminStudioTokens.metaCaption,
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

/// Mô tả một mục chọn trong thanh chuyển tab dạng viên thuốc `AdminStudioSegmentedBar`.
class AdminStudioSegmentItem<T> {
  /// Khởi tạo mục chọn với giá trị `value`, nhãn `label` và biểu tượng `icon` tùy chọn.
  const AdminStudioSegmentItem({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// Thanh chuyển phân đoạn đối xứng dạng viên thuốc nền trắng, chia đều độ rộng cho các mục chọn.
class AdminStudioSegmentedBar<T> extends StatelessWidget {
  /// Khởi tạo thanh chuyển phân đoạn với danh sách `items` và giá trị đang chọn `selectedValue`.
  const AdminStudioSegmentedBar({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onSelected,
    this.expandSegments = true,
  });

  final List<AdminStudioSegmentItem<T>> items;
  final T selectedValue;
  final ValueChanged<T>? onSelected;
  final bool expandSegments;

  /// Dựng thanh phân đoạn tự động tắt hoạt ảnh khi thiết bị bật chế độ giảm chuyển động.
  @override
  Widget build(BuildContext context) {
    final pillRadius = BorderRadius.circular(AdminStudioTokens.pillRadius);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    Widget buildSegment(AdminStudioSegmentItem<T> item) {
      final selected = item.value == selectedValue;
      return Semantics(
        button: true,
        selected: selected,
        enabled: onSelected != null,
        label: item.label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: pillRadius,
            onTap: onSelected == null ? null : () => onSelected!(item.value),
            child: AnimatedContainer(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              constraints: const BoxConstraints(minHeight: AppSpacing.touchMin),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s8,
              ),
              decoration: BoxDecoration(
                color:
                    selected ? AdminStudioTokens.obsidian : Colors.transparent,
                borderRadius: pillRadius,
              ),
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (item.icon != null) ...[
                      Icon(
                        item.icon,
                        size: 14,
                        color: selected
                            ? Colors.white
                            : AdminStudioTokens.iconMuted,
                      ),
                      const SizedBox(width: AppSpacing.s4),
                    ],
                    Text(
                      item.label,
                      maxLines: 1,
                      style: AdminStudioTokens.pillText.copyWith(
                        fontWeight:
                            selected ? FontWeight.w500 : FontWeight.w400,
                        color: selected
                            ? Colors.white
                            : AdminStudioTokens.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AdminStudioTokens.cardSurface,
        borderRadius: pillRadius,
        boxShadow: AdminStudioTokens.cardShadow,
      ),
      child: Row(
        mainAxisSize: expandSegments ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            if (expandSegments)
              Expanded(child: buildSegment(items[i]))
            else
              buildSegment(items[i]),
          ],
        ],
      ),
    );
  }
}

/// Nút bấm biểu tượng tròn không viền đảm bảo vùng nhận chạm trợ năng 48x48dp trên cổng Quản trị.
class AdminStudioCircleButton extends StatelessWidget {
  /// Khởi tạo nút biểu tượng tròn quản trị với chú thích trợ năng `tooltip`.
  const AdminStudioCircleButton({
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

  /// Dựng nút biểu tượng tròn hỗ trợ trạng thái sáng/tối và vô hiệu hóa.
  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final bg = circleColor ??
        (isDark ? AdminStudioTokens.obsidian : AdminStudioTokens.cardSurface);
    final fg = isDark
        ? Colors.white
        : (disabled ? AdminStudioTokens.inkSubtle : AdminStudioTokens.iconInk);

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
                  color: disabled ? bg.withValues(alpha: 0.55) : bg,
                  shape: BoxShape.circle,
                  boxShadow: isDark ? null : AdminStudioTokens.cardShadow,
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

/// Ảnh đại diện tròn không viền hiển thị ảnh mạng hoặc chữ cái viết tắt tên người dùng (tuân thủ quy tắc không dùng `CircleAvatar`).
class AdminStudioAvatar extends StatelessWidget {
  /// Khởi tạo ảnh đại diện quản trị từ tên `name` và đường dẫn `imageUrl` tùy chọn.
  const AdminStudioAvatar({
    super.key,
    required this.name,
    this.imageUrl,
    this.size = 40,
  });

  final String name;
  final String? imageUrl;
  final double size;

  String _extractInitials(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return 'A';
    final parts =
        cleaned.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      final first = parts.first.characters.first.toUpperCase();
      final last = parts.last.characters.first.toUpperCase();
      return '$first$last';
    }
    return cleaned.characters.first.toUpperCase();
  }

  /// Dựng ảnh đại diện tròn hoặc huy hiệu chữ viết tắt co giãn an toàn.
  @override
  Widget build(BuildContext context) {
    // Giải thuật co giãn chữ viết tắt (initials) an toàn trong khung tròn cố định khi phóng chữ 1.3x–2.0x.
    final safePadding = (size * 0.14).clamp(4.0, 8.0);
    final initialsBadge = Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(safePadding),
      decoration: const BoxDecoration(
        color: AdminStudioTokens.softCircle,
        shape: BoxShape.circle,
      ),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _extractInitials(name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AdminStudioTokens.pillText.copyWith(
              fontSize: size * 0.33,
              color: AdminStudioTokens.inkPrimary,
            ),
          ),
        ),
      ),
    );

    final trimmedUrl = imageUrl?.trim() ?? '';
    if (trimmedUrl.isNotEmpty && trimmedUrl != 'null' && trimmedUrl != '-') {
      return ClipOval(
        child: SizedBox(
          width: size,
          height: size,
          child: AppImage(
            imageUrl: trimmedUrl,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorWidget: initialsBadge,
          ),
        ),
      );
    }

    return initialsBadge;
  }
}

/// Nút lọc dạng viên thuốc không viền (nền đen tuyền khi đang chọn, nền trắng khi chưa chọn).
class AdminStudioFilterPill extends StatelessWidget {
  /// Khởi tạo nút lọc dạng viên thuốc với nhãn `label` và cờ `selected`.
  const AdminStudioFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.inactiveFill = AdminStudioTokens.cardSurface,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color inactiveFill;

  /// Dựng nút lọc dạng viên thuốc có nhãn trợ năng và hiệu ứng chuyển màu mượt.
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AdminStudioTokens.pillRadius),
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: AppSpacing.touchMin),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s16,
              vertical: AppSpacing.s8,
            ),
            decoration: BoxDecoration(
              color: selected ? AdminStudioTokens.obsidian : inactiveFill,
              borderRadius: BorderRadius.circular(AdminStudioTokens.pillRadius),
              boxShadow: selected ? null : AdminStudioTokens.cardShadow,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 14,
                    color:
                        selected ? Colors.white : AdminStudioTokens.iconMuted,
                  ),
                  const SizedBox(width: AppSpacing.s8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AdminStudioTokens.pillText.copyWith(
                      fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                      color: selected
                          ? Colors.white
                          : AdminStudioTokens.inkSecondary,
                    ),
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

/// Khung chọn dạng viên thuốc (pill dropdown) co giãn chiều cao tự động
/// khi người dùng tăng cỡ chữ hệ thống (1.3x–2.0x).
class AdminStudioPillDropdown<T> extends StatelessWidget {
  const AdminStudioPillDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.selectedItemBuilder,
    this.minHeight = AppSpacing.touchMin,
    this.width,
    this.maxWidth,
    this.isExpanded = true,
    this.fillColor = Colors.white,
    this.dropdownColor = Colors.white,
    this.menuBorderRadius = AppRadii.md,
    this.menuElevation = 6,
    this.border,
    this.boxShadow = AdminStudioTokens.cardShadow,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.s16,
      vertical: AppSpacing.s8,
    ),
    this.textStyle,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final DropdownButtonBuilder? selectedItemBuilder;
  final double minHeight;
  final double? width;
  final double? maxWidth;
  final bool isExpanded;
  final Color fillColor;
  final Color dropdownColor;
  final double menuBorderRadius;
  final int menuElevation;
  final BoxBorder? border;
  final List<BoxShadow>? boxShadow;
  final EdgeInsetsGeometry padding;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    // Giải thuật khung lọc Dropdown co giãn theo chiều dọc (minHeight) và chiều ngang (IntrinsicWidth + isExpanded) chống cắt/tràn chữ ở tỷ lệ font 1.3x–2.0x.
    final pill = Container(
      width: width,
      constraints: BoxConstraints(
        minHeight: minHeight,
        maxWidth: maxWidth ?? double.infinity,
      ),
      padding: padding,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(AdminStudioTokens.pillRadius),
        border: border,
        boxShadow: boxShadow,
      ),
      child: Theme(
        data: Theme.of(context).copyWith(
          focusColor: Colors.transparent,
          hoverColor: Colors.transparent,
          highlightColor: Colors.transparent,
          splashColor: Colors.transparent,
          canvasColor: dropdownColor,
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            isDense: true,
            dropdownColor: dropdownColor,
            elevation: menuElevation,
            borderRadius: BorderRadius.circular(menuBorderRadius),
            selectedItemBuilder: selectedItemBuilder,
            icon: Padding(
              padding: EdgeInsets.only(left: isExpanded ? 4 : 6),
              child: Icon(
                LucideIcons.chevronDown,
                size: 15,
                color: onChanged == null
                    ? AdminStudioTokens.inkSubtle
                    : AdminStudioTokens.iconSecondary,
              ),
            ),
            style: textStyle ??
                AdminStudioTokens.pillText.copyWith(
                  fontWeight: FontWeight.w400,
                  color: AdminStudioTokens.inkPrimary,
                ),
            items: items,
            onChanged: onChanged,
          ),
        ),
      ),
    );

    if (isExpanded || width != null) {
      return pill;
    }
    return IntrinsicWidth(child: pill);
  }
}
