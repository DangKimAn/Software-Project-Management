import 'package:flutter/material.dart';
import '../../../../app/theme/app_motion.dart';
import '../../../../app/theme/app_radii.dart';
import '../../../../core/haptics/app_haptics.dart';
import '../../../../shared/widgets/app_image.dart';

/// Khung trình chiếu ảnh vuốt ngang của thẻ biệt thự kèm chấm chỉ báo vị trí động cô lập lớp vẽ.
///
/// Giải thuật tối ưu trình chiếu ảnh không giật khung hình (`Isolated Carousel Indicator & RepaintBoundary`):
/// - Bọc toàn bộ carousel trong `RepaintBoundary` để tách biệt tầng raster ảnh với danh sách cuộn dọc bên ngoài.
/// - Quản lý chỉ số ảnh hiện tại bằng `ValueNotifier<int>` + `ValueListenableBuilder<int>` bao riêng dãy chấm chỉ báo,
///   giúp thao tác vuốt ngang không bao giờ gọi `setState` rebuild lại `PageView` và cây ảnh.
class PropertyImageCarousel extends StatefulWidget {
  /// Danh sách đường dẫn ảnh mạng hoặc tài nguyên nội bộ của biệt thự.
  final List<String> imageUrls;

  /// Tỷ lệ khung hình cố định của vùng ảnh (mặc định `4 / 3`).
  final double aspectRatio;

  /// Bán kính bo góc cho khung cắt ảnh `ClipRRect`.
  final BorderRadius borderRadius;

  /// Khởi tạo bộ trình chiếu ảnh `PropertyImageCarousel`.
  const PropertyImageCarousel({
    super.key,
    required this.imageUrls,
    this.aspectRatio = 4 / 3,
    this.borderRadius = AppRadii.roundedCard,
  });

  @override
  State<PropertyImageCarousel> createState() => _PropertyImageCarouselState();
}

class _PropertyImageCarouselState extends State<PropertyImageCarousel> {
  late final PageController _pageController;
  final ValueNotifier<int> _currentIndexNotifier = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _currentIndexNotifier.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.imageUrls.isNotEmpty
        ? widget.imageUrls
        : const ['assets/images/NDT05929-HDR1.jpg'];

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: widget.borderRadius,
        child: AspectRatio(
          aspectRatio: widget.aspectRatio,
          child: Stack(
            children: [
              PageView.builder(
                controller: _pageController,
                itemCount: images.length,
                onPageChanged: (index) {
                  _currentIndexNotifier.value = index;
                  AppHaptics.selection();
                },
                itemBuilder: (context, index) {
                  final url = images[index];
                  return AppImage(
                    url: url,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                  );
                },
              ),

              // Dots indicator isolated via ValueListenableBuilder (zero PageView rebuilds on swipe)
              if (images.length > 1)
                Positioned(
                  bottom: 10,
                  left: 0,
                  right: 0,
                  child: ValueListenableBuilder<int>(
                    valueListenable: _currentIndexNotifier,
                    builder: (context, currentIndex, _) {
                      final animDuration = AppMotion.resolveDuration(
                        context,
                        AppMotion.fast,
                      );
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(images.length, (idx) {
                          final isActive = idx == currentIndex;
                          return AnimatedContainer(
                            duration: animDuration,
                            curve: AppMotion.appleEaseOut,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: isActive ? 16 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: isActive
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(3),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x33000000),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                          );
                        }),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
