/// Hệ thống thang khoảng cách (Spacing Scale) theo bội số 4 logical pixel cho toàn bộ bố cục giao diện.
///
/// Cung cấp cả tên ngữ nghĩa (`xxs`..`xxxl`), bí danh số học (`s4`..`s40`) và lề chuẩn cho màn hình / thẻ.
abstract final class AppSpacing {
  static const double xxs = 4.0;
  static const double xs = 8.0;
  static const double sm = 12.0;
  static const double md = 16.0;
  static const double lg = 20.0;
  static const double xl = 24.0;
  static const double xxl = 32.0;
  static const double xxxl = 40.0;

  // Numeric scale aliases
  static const double s4 = xxs;
  static const double s8 = xs;
  static const double s12 = sm;
  static const double s16 = md;
  static const double s20 = lg;
  static const double s24 = xl;
  static const double s32 = xxl;
  static const double s40 = xxxl;

  // Screen horizontal margins
  static const double screenMargin = 16.0;
  static const double cardPadding = 16.0;

  // Touch target invariants (agent/dimensional-drawing T1 & FLUTTER_RULES Sec. 13)
  static const double touchMin = 44.0;
  static const double touchTarget = 48.0;

  // Dialog & modal layout spacing codes (S1, S3, S7, V1)
  static const double dialogPad = xl; // 24.0
  static const double dialogSectionGap = md; // 16.0
  static const double dialogActionGap = sm; // 12.0
  static const double viewportMarginH = md; // 16.0
  static const double viewportMarginV = xl; // 24.0

  // Giải thuật tính vùng bao đổ bóng tối thiểu (Shadow Envelope E1, E2, E3) theo agent/dimensional-drawing:
  // - E1 (trên)    = max(0, blurRadius + spreadRadius - offsetY)
  // - E2 (hai bên) = max(0, blurRadius + spreadRadius)
  // - E3 (dưới)    = max(0, blurRadius + spreadRadius + offsetY)
  // Dùng để đảm bảo padding của vùng chứa luôn >= vùng bao bóng, tránh cắt bóng trong ScrollView/ClipRRect.
  static ({double top, double side, double bottom}) shadowEnvelope({
    required double blurRadius,
    double spreadRadius = 0.0,
    double offsetY = 0.0,
  }) {
    final top = blurRadius + spreadRadius - offsetY;
    final side = blurRadius + spreadRadius;
    final bottom = blurRadius + spreadRadius + offsetY;
    return (
      top: top > 0 ? top : 0.0,
      side: side > 0 ? side : 0.0,
      bottom: bottom > 0 ? bottom : 0.0,
    );
  }
}
