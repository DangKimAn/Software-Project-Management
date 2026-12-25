import 'package:flutter/material.dart';

/// Shared light luxury radii. Fullscreen media and system bars stay square.
/// Tập hợp hằng số độ bo góc (Border Radius) chuẩn của hệ thống thiết kế Light Luxury.
///
/// Thống nhất bo góc dạng viên thuốc (`pill = 999.0`) cho nút bấm / thanh tìm kiếm / chip,
/// bo góc mềm cho thẻ biệt thự (`card = 24.0`), hộp thoại (`modal = 28.0`) và ngăn kéo đáy (`bottomSheetTop = 32.0`).
abstract final class AppRadii {
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double control = 12.0;
  static const double md = 16.0;
  static const double lg = 20.0;
  static const double button = 999.0;
  static const double input = 24.0;
  static const double search = pill;
  static const double chip = pill;
  static const double table = 16.0;
  static const double card = 24.0;
  static const double modal = 28.0;
  static const double dropdown = 24.0;
  static const double panel = 24.0;
  static const double popover = 30.0;
  static const double bottomSheetTop = 32.0;
  static const double heroCardMobile = 32.0;
  static const double heroCardDesktop = 32.0;
  static const double pill = 999.0;

  // Giải thuật tính bán kính bo góc đồng tâm (Concentric Corner Radius) theo agent/dimensional-drawing:
  // Áp dụng công thức R2 = max(minRadius, R1 - B - S6) trong đó R1 là bán kính khung ngoài,
  // B là độ dày viền và S6 là khoảng đệm lùi vào trong để hai cung tròn có chung tâm hình học.
  static double concentricInner({
    required double outer,
    double border = 1.0,
    required double inset,
    double minRadius = xs,
  }) {
    final derived = outer - border - inset;
    return derived > minRadius ? derived : minRadius;
  }

  /// Bán kính đồng tâm suy diễn cho vùng lồng trong thẻ (`R1=24, B=1, S6=12 -> R2=11`).
  static const double cardInner = 11.0;

  /// Bán kính đồng tâm suy diễn cho vùng lồng trong hộp thoại (`R1=28, B=1, S6=12 -> R2=15`).
  static const double modalInner = 15.0;

  static const BorderRadius roundedSm = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius roundedControl =
      BorderRadius.all(Radius.circular(control));
  static const BorderRadius roundedMd = BorderRadius.all(Radius.circular(md));
  static const BorderRadius roundedButton =
      BorderRadius.all(Radius.circular(button));
  static const BorderRadius roundedInput =
      BorderRadius.all(Radius.circular(input));
  static const BorderRadius roundedCard =
      BorderRadius.all(Radius.circular(card));
  static const BorderRadius roundedCardInner =
      BorderRadius.all(Radius.circular(cardInner));
  static const BorderRadius roundedModal =
      BorderRadius.all(Radius.circular(modal));
  static const BorderRadius roundedModalInner =
      BorderRadius.all(Radius.circular(modalInner));
  static const BorderRadius roundedPopover =
      BorderRadius.all(Radius.circular(popover));
  static const BorderRadius roundedPill =
      BorderRadius.all(Radius.circular(pill));
  static const BorderRadius roundedBottomSheet = BorderRadius.vertical(
    top: Radius.circular(bottomSheetTop),
  );
}
