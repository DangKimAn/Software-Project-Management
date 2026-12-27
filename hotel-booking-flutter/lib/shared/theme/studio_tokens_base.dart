import 'package:flutter/material.dart';
import '../../app/theme/app_radii.dart';
import '../../app/theme/app_spacing.dart';
import '../../app/theme/app_typography.dart';

/// Nền tảng token dùng chung cho giao diện Studio Minimalist (Cổng Quản trị và Cổng Chủ nhà).
///
/// Giải thuật đồng nhất hình học theo `agent/dimensional-drawing`:
/// - Gom toàn bộ biến trung tính, vùng bao bóng đổ và bán kính bo góc đồng tâm về một nguồn duy nhất
///   để triệt tiêu sự trôi dạt giữa `AdminStudioTokens` và `HostStudioTokens`.
/// - Áp dụng công thức đồng tâm `R2 = R1 - B - S6`:
///   + Khung nhóm ngoài `groupRadius = 28.0`, viền `B = 1.0`, đệm lùi `S6 = 12.0` -> `cardRadius = 15.0`.
///   + Thẻ Bento ngoài desktop `bentoCardRadius = 24.0`, viền `B = 1.0`, đệm lùi `S6 = 12.0` -> `bentoInnerRadius = 11.0`.
/// - Mọi `TextStyle` chuẩn Studio đều dùng cỡ chữ số nguyên và có `height >= 1.20` an toàn dấu tiếng Việt/Hàn.
abstract final class StudioTokensBase {
  // ── Shared Neutral Surfaces ──
  static const Color groupSurface = Color(0xFFF7F8FA);
  static const Color groupBorder = Color(0xFFFFFFFF);
  static const Color hairline = Color(0xFFECEEF2);
  static const Color cardSurface = Color(0xFFFFFFFF);
  static const Color softCircle = Color(0xFFF3F4F7);

  static const Color frostedHeaderFill = Color(0xD8F2F4F7);
  static const Color frostedDockFill = Color(0xDCFFFFFF);
  static const Color frostedDockBorder = Color(0xE6FFFFFF);

  // ── Shared Monochrome Ink Palette ──
  static const Color obsidian = Color(0xFF141416);
  static const Color obsidianPressed = Color(0xFF27272A);
  static const Color inkPrimary = Color(0xFF141416);
  static const Color inkSecondary = Color(0xFF525866);
  static const Color inkMuted = Color(0xFF7B818F);
  static const Color inkSubtle = Color(0xFF9AA0AC);
  static const Color iconSecondary = Color(0xFF525866);
  static const Color iconMuted = Color(0xFF858B98);

  // ── Concentric Radii (R2 = R1 - B - S6) ──
  static const double groupInset = AppSpacing.s12; // S6 = 12.0
  static const double groupBorderWidth = 1.0; // B = 1.0
  static const double groupRadius = 28.0; // R1 = 28.0
  static const double cardRadius = 15.0; // R2 = 28 - 1 - 12 = 15.0
  static const double bentoCardRadius = AppRadii.card; // 24.0
  static const double bentoInnerRadius = AppRadii.cardInner; // 11.0
  static const double bentoBoardRadius = AppRadii.bottomSheetTop; // 32.0
  static const double dockRadius = 28.0;
  static const double modalRadius = AppRadii.modal; // 28.0
  static const double pillRadius = AppRadii.pill; // 999.0

  // ── Shared Blur Sigmas (GPU-optimized Apple frost: sigma 10 cuts Gaussian blur shader cost by ~75% vs sigma 24) ──
  static const double dockBlurSigma = 10.0;
  static const double headerBlurSigma = 10.0;

  // ── Soft Ambient Shadows ──
  static const List<BoxShadow> groupShadow = [
    BoxShadow(
      color: Color(0x060F172A),
      blurRadius: 20,
      offset: Offset(0, 6),
    ),
  ];

  static const List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x050F172A),
      blurRadius: 12,
      offset: Offset(0, 3),
    ),
  ];

  static const List<BoxShadow> dockShadow = [
    BoxShadow(
      color: Color(0x100F172A),
      blurRadius: 28,
      offset: Offset(0, -4),
    ),
  ];

  // ── Shared Integer Typography (explicit line-height >= 1.20) ──
  static const TextStyle headerEyebrow = TextStyle(
    fontFamily: AppTypography.textFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.05,
    color: inkMuted,
    height: 1.3,
  );

  static const TextStyle headerTitle = TextStyle(
    fontFamily: AppTypography.primaryFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.45,
    color: inkPrimary,
    height: 1.25,
  );

  static const TextStyle sectionTitle = TextStyle(
    fontFamily: AppTypography.primaryFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 16,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.28,
    color: inkPrimary,
    height: 1.32,
  );

  static const TextStyle kpiValue = TextStyle(
    fontFamily: AppTypography.primaryFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 26,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.65,
    color: inkPrimary,
    height: 1.2,
  );

  static const TextStyle kpiLabel = TextStyle(
    fontFamily: AppTypography.textFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.04,
    color: inkMuted,
    height: 1.35,
  );

  static const TextStyle cardTitle = TextStyle(
    fontFamily: AppTypography.primaryFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.22,
    color: inkPrimary,
    height: 1.35,
  );

  static const TextStyle cardSubtitle = TextStyle(
    fontFamily: AppTypography.textFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.04,
    color: inkMuted,
    height: 1.35,
  );

  static const TextStyle bodyRegular = TextStyle(
    fontFamily: AppTypography.textFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.05,
    color: inkSecondary,
    height: 1.45,
  );

  static const TextStyle metaCaption = TextStyle(
    fontFamily: AppTypography.textFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.02,
    color: inkMuted,
    height: 1.35,
  );

  static const TextStyle pillText = TextStyle(
    fontFamily: AppTypography.textFontFamily,
    fontFamilyFallback: AppTypography.fontFallbacks,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.06,
    height: 1.25,
  );
}
