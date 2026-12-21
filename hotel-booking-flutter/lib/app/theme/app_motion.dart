import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';

/// Hệ thống chuẩn chuyển động và vật lý cuộn toàn cục chuẩn Apple (iOS / macOS) cho toàn bộ ứng dụng.
///
/// Giải thuật chuẩn hóa nhịp chuyển động toàn hệ thống (`Apple Motion Tokens`):
/// - Sử dụng đường cong giảm tốc sắc nét kiểu Apple (`Cubic(0.22, 1.0, 0.36, 1.0)`) và độ nảy nhẹ (`Cubic(0.18, 1.25, 0.32, 1.0)`)
///   với thời lượng ngắn (`110ms` chạm nhấn, `180ms` vi tương tác, `240ms` chuyển đổi khung chứa).
/// - Tự động rút toàn bộ thời lượng về `Duration.zero` khi hệ điều hành hoặc người dùng bật trợ năng giảm chuyển động
///   (`MediaQuery.disableAnimationsOf(context)` hoặc `AccessibilityFeatures.reduceMotion`).
abstract final class AppMotion {
  /// Thời lượng phản hồi chạm xuống tức thì (< 120ms, cảm giác bám tay tức thời chuẩn iOS).
  static const Duration pressDown = Duration(milliseconds: 110);

  /// Thời lượng bật hồi sau khi nhả tay hoặc chuyển trạng thái nút/chip/tab.
  static const Duration fast = Duration(milliseconds: 180);

  /// Thời lượng chuyển cảnh khung chứa, header ghim và hộp thoại chuẩn Apple.
  static const Duration standard = Duration(milliseconds: 240);

  /// Thời lượng chuyển cảnh trang web rộng nhẹ nhàng không gây nặng khung hình.
  static const Duration webPageFade = Duration(milliseconds: 160);

  /// Đường cong giảm tốc mượt chuẩn Apple (`easeOutQuint`-like cubic).
  static const Curve appleEaseOut = Cubic(0.22, 1.0, 0.36, 1.0);

  /// Đường cong thoát nhanh cho chuyển cảnh đóng/ẩn.
  static const Curve appleEaseIn = Cubic(0.4, 0.0, 1.0, 1.0);

  /// Đường cong đàn hồi nhẹ cho thao tác nhả nút hoặc bật nảy biểu tượng.
  static const Curve appleSpringOut = Cubic(0.2, 1.15, 0.3, 1.0);

  /// Vùng đệm dựng trước ngoài khung nhìn (`cacheExtent`) giúp cuộn 60/120Hz không bị khựng khi dựng thẻ mới.
  static const double defaultListCacheExtent = 720.0;

  /// Kiểm tra chế độ giảm chuyển động hợp nhất giữa `MediaQuery` và cờ `AccessibilityFeatures.reduceMotion` của iOS/Android.
  static bool isReduceMotionEnabled(BuildContext context) {
    final mediaDisable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final platformReduce = WidgetsBinding
        .instance.platformDispatcher.accessibilityFeatures.reduceMotion;
    return mediaDisable || platformReduce;
  }

  /// Trả về `Duration.zero` nếu bật giảm chuyển động, ngược lại giữ nguyên `duration`.
  static Duration resolveDuration(BuildContext context, Duration duration) {
    return isReduceMotionEnabled(context) ? Duration.zero : duration;
  }
}

/// Hành vi cuộn đàn hồi chuẩn Apple áp dụng toàn cục qua `MaterialApp.scrollBehavior`.
///
/// Giải thuật vật lý cuộn đa nền tảng (`AppleGlobalScrollBehavior`):
/// - Kích hoạt `BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())` cho trải nghiệm kéo thả có quán tính
///   và độ nảy đầu/cuối trang mượt như iOS trên cả Android, iOS và Flutter Web.
/// - Loại bỏ hoàn toàn `GlowingOverscrollIndicator` của Android cũ để không sinh thêm lớp vẽ GPU thừa.
/// - Mở rộng `dragDevices` gồm cảm ứng, chuột, bàn di chuột (trackpad) và bút cảm ứng giúp thao tác kéo carousel
///   trên Flutter Web / máy tính bảng tự nhiên như thiết bị Apple.
class AppleGlobalScrollBehavior extends MaterialScrollBehavior {
  const AppleGlobalScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}

/// Bộ chuyển trang mờ nhanh thuần composited dành riêng cho nền tảng Web màn hình rộng.
///
/// Giải thuật tối ưu chuyển trang Web (`WebSubtleFadePageTransitionsBuilder`):
/// Chỉ dùng `FadeTransition` 160ms với `AppMotion.appleEaseOut` (không trượt ngang nặng layout),
/// tự bỏ qua hoạt ảnh khi bật Reduce Motion.
class WebSubtleFadePageTransitionsBuilder extends PageTransitionsBuilder {
  const WebSubtleFadePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (AppMotion.isReduceMotionEnabled(context)) {
      return child;
    }
    return FadeTransition(
      opacity: CurvedAnimation(
        parent: animation,
        curve: AppMotion.appleEaseOut,
      ),
      child: child,
    );
  }
}
