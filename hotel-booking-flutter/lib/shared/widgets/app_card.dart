import 'package:flutter/material.dart';

/// Khung thẻ bề mặt dùng chung đồng bộ bo góc từ `CardTheme`, hỗ trợ viền mảnh và phản hồi chạm `InkWell`.
class AppCard extends StatelessWidget {
  /// Nội dung giao diện bên trong thẻ.
  final Widget child;

  /// Khoảng đệm bên trong thẻ (mặc định `EdgeInsets.all(16)`).
  final EdgeInsetsGeometry? padding;

  /// Khoảng cách lề bên ngoài thẻ.
  final EdgeInsetsGeometry? margin;

  /// Hàm xử lý khi người dùng chạm vào thẻ (`null` nếu thẻ chỉ hiển thị tĩnh).
  final VoidCallback? onTap;

  /// Màu nền tùy chỉnh ghi đè màu thẻ mặc định của chủ đề.
  final Color? backgroundColor;

  /// Viền khung tùy chọn khớp tự động với bán kính bo góc của `cardTheme`.
  final Border? border;

  /// Cho phép bật/tắt đổ bóng theo cấu hình `cardTheme` (`false` đặt `elevation = 0`).
  final bool showShadow;

  /// Khởi tạo khung thẻ bề mặt dùng chung `AppCard`.
  const AppCard(
      {super.key,
      required this.child,
      this.padding,
      this.margin,
      this.onTap,
      this.backgroundColor,
      this.border,
      this.showShadow = true});

  /// Dựng `Card` cắt khử răng cưa kèm lớp `InkWell` khớp bán kính bo góc chủ đề, tránh vẽ viền đôi khi truyền `border`.
  @override
  Widget build(BuildContext context) {
    // Giải thuật hợp nhất viền thẻ đơn lớp (Single-Border Shape Merging):
    // Đọc hình dạng mặc định từ CardTheme; nếu caller truyền `border`, chỉ thay thế thuộc tính `side`
    // trực tiếp trên RoundedRectangleBorder của Card thay vì vẽ thêm BoxDecoration.border bên trong Ink.
    final baseShape = Theme.of(context).cardTheme.shape;
    ShapeBorder? effectiveShape = baseShape;
    final customBorderSide =
        border == null ? null : _extractUniformBorderSide(border!);
    if (customBorderSide != null && baseShape is RoundedRectangleBorder) {
      effectiveShape = baseShape.copyWith(side: customBorderSide);
    }

    return Card(
      margin: margin,
      color: backgroundColor,
      shape: effectiveShape,
      elevation: showShadow ? null : 0,
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: (border != null && customBorderSide == null)
            ? BoxDecoration(
                border: border,
                borderRadius: baseShape is RoundedRectangleBorder
                    ? baseShape.borderRadius
                    : null,
              )
            : null,
        child: InkWell(
          onTap: onTap,
          customBorder: effectiveShape,
          child: Padding(
            padding: padding ?? const EdgeInsets.all(16),
            child: child,
          ),
        ),
      ),
    );
  }

  static BorderSide? _extractUniformBorderSide(Border border) {
    if (border.isUniform) {
      return border.top;
    }
    return null;
  }
}
