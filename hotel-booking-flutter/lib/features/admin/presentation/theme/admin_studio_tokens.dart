import 'package:flutter/material.dart';
import 'package:hotel_booking_flutter/app/theme/app_colors.dart';
import 'package:hotel_booking_flutter/app/theme/app_radii.dart';
import 'package:hotel_booking_flutter/app/theme/app_spacing.dart';
import 'package:hotel_booking_flutter/shared/theme/studio_tokens_base.dart';

/// Bộ token thiết kế phong cách Studio Minimalist dành riêng cho cổng Quản trị (bố cục thẻ Bento nổi trên nền sứ mờ, tách biệt hoàn toàn với token của Khách và Chủ nhà).
abstract final class AdminStudioTokens {
  // ── Surfaces & Frosted Layers ──
  /// Màu nền sứ lạnh giúp các thẻ trắng và khung kính mờ nổi bật rõ nét.
  static const Color canvas = Color(0xFFF2F4F7);

  /// Bề mặt khung gom nhóm bên ngoài cho từng phân khu chức năng.
  static const Color groupSurface = Color(0xFFF7F8FA);

  /// Màu phủ bán trong suốt khi kết hợp hiệu ứng làm mờ kính hoặc viền sáng trắng.
  static const Color groupGlassFill = Color(0xD9F8F9FB);

  /// Viền sáng trắng tạo hiệu ứng phản quang nhẹ cho khung nhóm Bento.
  static const Color groupBorder = Color(0xFFFFFFFF);

  /// Đường phân cách mảnh nhẹ giữa các bề mặt sáng mà không gây nặng nề.
  static const Color hairline = Color(0xFFECEEF2);

  /// Bề mặt thẻ con màu trắng tinh bên trong khung nhóm.
  static const Color cardSurface = Color(0xFFFFFFFF);

  /// Nền xám trung tính dịu cho huy hiệu tròn nhỏ, chữ viết tắt và ô nhập dạng viên thuốc.
  static const Color softCircle = Color(0xFFF3F4F7);

  /// Lớp phủ kính mờ cho thanh tiêu đề trên cùng và thanh điều hướng dưới đáy.
  static const Color frostedHeaderFill = Color(0xCCF2F4F7);
  static const Color frostedDockFill = Color(0xCFffffff);
  static const Color frostedDockBorder = Color(0xE6FFFFFF);

  // ── Studio Monochrome Ink Palette ──
  /// Màu mực đen tuyền chủ đạo cho nút chọn đang kích hoạt, con số KPI và nút hành động chính.
  static const Color obsidian = Color(0xFF141416);
  static const Color obsidianPressed = Color(0xFF27272A);

  /// Hệ phân cấp màu chữ tinh gọn có độ tương phản và khả năng đọc cao.
  static const Color inkPrimary = Color(0xFF141416);
  static const Color inkSecondary = Color(0xFF525866);
  static const Color inkMuted = Color(0xFF7B818F);
  static const Color inkSubtle = Color(0xFF9AA0AC);

  /// Hệ màu biểu tượng thanh mảnh theo mức độ ưu tiên thị giác.
  static const Color iconInk = Color(0xFF18181B);
  static const Color iconSecondary = Color(0xFF525866);
  static const Color iconMuted = Color(0xFF858B98);

  // ── Semantic Status (Soft Studio Tints) ──
  static const Color successInk = AppColors.success;
  static const Color successTint = Color(0xFFECFDF5);
  static const Color warningInk = AppColors.warning;
  static const Color warningTint = Color(0xFFFFFBEB);
  static const Color dangerInk = AppColors.error;
  static const Color dangerTint = Color(0xFFFFF1F2);

  // ── Desktop Bento White-Theme Tokens (Host Bento Studio Sync) ──
  static const Color bentoWhiteCanvas = Color(0xFFFAFAFC);
  static const Color bentoCardBorder = Color(0xFFECEEF2);
  static const Color bentoSoftPanel = Color(0xFFF7F8FA);
  static const Color bentoNavInk = Color(0xFF3B4552);
  static const Color bentoDivider = Color(0xFFD5DAE0);
  static const Color bentoRoseCta = Color(0xFFE11D48);
  static const Color bentoRoseShadow = Color(0x4DE11D48);
  static const Color bentoSolidEmerald = Color(0xFF059669);
  static const Color bentoSolidIndigo = Color(0xFF4F46E5);
  static const Color bentoSolidAmber = Color(0xFFD97706);
  static const Color bentoSolidSlate = Color(0xFF4B5563);
  static const Color bentoSolidDark = Color(0xFF111827);
  static const double bentoCardRadius = StudioTokensBase.bentoCardRadius;
  static const double bentoInnerRadius = StudioTokensBase.bentoInnerRadius;
  static const double bentoBoardRadius = StudioTokensBase.bentoBoardRadius;

  static const List<BoxShadow> bentoCardShadow = [
    BoxShadow(
      color: Color(0x090F172A),
      blurRadius: 16,
      offset: Offset(0, 4),
    ),
  ];

  // ── Radii (Concentric: R2 = R1 - B - S6 = 28 - 1 - 12 = 15) ──
  static const double groupRadius = StudioTokensBase.groupRadius;
  static const double cardRadius = StudioTokensBase.cardRadius;
  static const double dockRadius = StudioTokensBase.dockRadius;
  static const double modalRadius = StudioTokensBase.modalRadius;
  static const double pillRadius = StudioTokensBase.pillRadius;

  // ── Blur Sigmas ──
  static const double dockBlurSigma = StudioTokensBase.dockBlurSigma;
  static const double headerBlurSigma = StudioTokensBase.headerBlurSigma;

  // ── Soft Ambient Shadows (Whisper-light, never heavy) ──
  static const List<BoxShadow> groupShadow = StudioTokensBase.groupShadow;
  static const List<BoxShadow> cardShadow = StudioTokensBase.cardShadow;
  static const List<BoxShadow> dockShadow = StudioTokensBase.dockShadow;

  // ── Typography (Sleek SF Pro weights — zero chunky w800, explicit line-height >= 1.20) ──
  static const TextStyle headerEyebrow = StudioTokensBase.headerEyebrow;
  static const TextStyle headerGreeting = StudioTokensBase.headerTitle;
  static const TextStyle sectionTitle = StudioTokensBase.sectionTitle;
  static const TextStyle kpiValue = StudioTokensBase.kpiValue;
  static const TextStyle kpiLabel = StudioTokensBase.kpiLabel;
  static const TextStyle cardTitle = StudioTokensBase.cardTitle;
  static const TextStyle cardSubtitle = StudioTokensBase.cardSubtitle;
  static const TextStyle bodyRegular = StudioTokensBase.bodyRegular;
  static const TextStyle metaCaption = StudioTokensBase.metaCaption;
  static const TextStyle pillText = StudioTokensBase.pillText;

  // ── Studio Button Styles (Touch Target >= 44dp per dimensional-drawing T1) ──
  static final ButtonStyle primaryPillButton = ElevatedButton.styleFrom(
    backgroundColor: obsidian,
    foregroundColor: Colors.white,
    disabledBackgroundColor: const Color(0xFFE4E6EB),
    disabledForegroundColor: inkSubtle,
    elevation: 0,
    shadowColor: Colors.transparent,
    minimumSize: const Size(AppSpacing.touchTarget, AppSpacing.touchMin),
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.s20,
      vertical: AppSpacing.s12,
    ),
    textStyle: pillText.copyWith(fontSize: 13),
    shape: const StadiumBorder(),
  );

  static final ButtonStyle compactPrimaryPillButton = ElevatedButton.styleFrom(
    backgroundColor: obsidian,
    foregroundColor: Colors.white,
    disabledBackgroundColor: const Color(0xFFE4E6EB),
    disabledForegroundColor: inkSubtle,
    elevation: 0,
    shadowColor: Colors.transparent,
    minimumSize: const Size(AppSpacing.touchTarget, AppSpacing.touchMin),
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.s16,
      vertical: AppSpacing.s8,
    ),
    textStyle: pillText,
    shape: const StadiumBorder(),
  );

  static final ButtonStyle secondaryPillButton = OutlinedButton.styleFrom(
    backgroundColor: Colors.white,
    foregroundColor: inkPrimary,
    disabledForegroundColor: inkSubtle,
    elevation: 0,
    minimumSize: const Size(AppSpacing.touchTarget, AppSpacing.touchMin),
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.s16,
      vertical: AppSpacing.s12,
    ),
    side: const BorderSide(color: hairline, width: 1),
    textStyle: pillText.copyWith(fontSize: 13),
    shape: const StadiumBorder(),
  );

  static final ButtonStyle compactSecondaryPillButton =
      OutlinedButton.styleFrom(
    backgroundColor: softCircle,
    foregroundColor: inkPrimary,
    disabledForegroundColor: inkSubtle,
    elevation: 0,
    minimumSize: const Size(AppSpacing.touchTarget, AppSpacing.touchMin),
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.s16,
      vertical: AppSpacing.s8,
    ),
    side: BorderSide.none,
    textStyle: pillText,
    shape: const StadiumBorder(),
  );

  static final ButtonStyle compactIconActionButton = ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? softCircle.withValues(alpha: 0.6)
          : softCircle,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled) ? inkSubtle : iconInk,
    ),
    iconColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled) ? inkSubtle : iconInk,
    ),
    overlayColor: WidgetStatePropertyAll(obsidian.withValues(alpha: 0.05)),
    elevation: const WidgetStatePropertyAll(0),
    shadowColor: const WidgetStatePropertyAll(Colors.transparent),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    minimumSize: const WidgetStatePropertyAll(
      Size(AppSpacing.touchMin, AppSpacing.touchMin),
    ),
    fixedSize: const WidgetStatePropertyAll(
      Size(AppSpacing.touchMin, AppSpacing.touchMin),
    ),
    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
    side: const WidgetStatePropertyAll(BorderSide.none),
    shape: const WidgetStatePropertyAll(CircleBorder()),
  );

  static final ButtonStyle circlePagerButton = OutlinedButton.styleFrom(
    backgroundColor: Colors.white,
    foregroundColor: inkPrimary,
    disabledForegroundColor: inkSubtle,
    minimumSize: const Size(AppSpacing.touchMin, AppSpacing.touchMin),
    padding: EdgeInsets.zero,
    side: BorderSide.none,
    shape: const CircleBorder(),
  );

  /// Tạo trang trí ô tìm kiếm bo tròn dạng viên thuốc dùng chung trên cổng Quản trị.
  static InputDecoration searchPillDecoration({
    required String hintText,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: cardSubtitle.copyWith(color: inkSubtle, fontSize: 13),
      filled: true,
      fillColor: Colors.white,
      prefixIcon: Icon(
        prefixIcon,
        size: 16,
        color: iconMuted,
      ),
      prefixIconConstraints: const BoxConstraints(
        minWidth: AppSpacing.touchMin,
        minHeight: AppSpacing.touchMin,
      ),
      suffixIcon: suffixIcon,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s16,
        vertical: AppSpacing.s12,
      ),
      border: const OutlineInputBorder(
        borderRadius: AppRadii.roundedPill,
        borderSide: BorderSide.none,
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: AppRadii.roundedPill,
        borderSide: BorderSide.none,
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: AppRadii.roundedPill,
        borderSide: BorderSide(color: obsidian, width: 1.1),
      ),
    );
  }

  /// Tạo trang trí ô nhập văn bản nhiều dòng (lý do từ chối, ghi chú kiểm duyệt) có viền báo lỗi rõ ràng.
  static InputDecoration multilineDecoration({
    String? hintText,
    String? labelText,
    String? errorText,
  }) {
    final borderRadius = BorderRadius.circular(AppRadii.lg);
    return InputDecoration(
      hintText: hintText,
      labelText: labelText,
      errorText: errorText,
      hintStyle: cardSubtitle.copyWith(color: inkSubtle, fontSize: 13),
      labelStyle: cardSubtitle.copyWith(fontSize: 13),
      errorStyle: metaCaption.copyWith(
        color: dangerInk,
        fontWeight: FontWeight.w500,
      ),
      filled: true,
      fillColor: softCircle,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s16,
        vertical: AppSpacing.s16,
      ),
      border: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: const BorderSide(color: obsidian, width: 1.2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: const BorderSide(color: dangerInk, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: const BorderSide(color: dangerInk, width: 1.2),
      ),
    );
  }
}
