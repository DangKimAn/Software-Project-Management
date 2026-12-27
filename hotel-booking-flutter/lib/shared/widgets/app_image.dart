import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/app_motion.dart';
import '../../core/config/app_config.dart';
import '../../core/media/app_media_helper.dart';
import '../../core/security/url_security_validator.dart';
import 'app_image_web_fallback_stub.dart'
    if (dart.library.html) 'app_image_web_fallback_web.dart' as web_fallback;

/// Bộ hiển thị hình ảnh thống nhất có giải mã đúng kích thước DPR (`cacheWidth` hữu hạn),
/// chống nhấp nháy khung hình (`gaplessPlayback: true`) và hỗ trợ dự phòng mượt cho cả Mobile lẫn Flutter Web.
///
/// Unified image loader supporting:
/// - Full HTTP/HTTPS URLs
/// - Backend-relative paths (`/uploads/...`) resolved against `AppConfig.apiBaseUrl`
/// - Source goc frontend asset paths (`/src/assets/img/...`, `assets/images/...`) mapped to bundled `assets/images/`
class AppImage extends StatelessWidget {
  final String? imageUrl;
  final String? url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Alignment alignment;
  final BorderRadius? borderRadius;
  final Widget? errorWidget;

  /// Trần kích thước pixel vật lý khi giải mã bitmap (mặc định `1080px` cho thẻ, có thể nâng `1600px` cho Hero/Gallery).
  final int maxDecodeWidthPx;

  const AppImage({
    super.key,
    this.imageUrl,
    this.url,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.alignment = Alignment.center,
    this.borderRadius,
    this.errorWidget,
    this.maxDecodeWidthPx = AppMediaHelper.maxCardDecodeDimensionPx,
  });

  static const List<String> _bundledAssetFiles = [
    '19tranphu.jpg',
    '343vothisau.jpg',
    'casamar.jpg',
    'lacase.jpg',
    'diamond.jpg',
    'mocnhien.jpg',
    'nabi.JPG',
    's07.jpg',
    'sunset.jpg',
    '109tranphu.jpg',
    '11tranphu.jpg',
    '16022ahht.jpg',
    '16hahuytap.jpg',
    '1phanhuychu.jpg',
    '22012aphanchutrinh.jpg',
    '6nguyentuan.jpg',
    '87tranphu.jpg',
    'a3dtt.jpg',
    'b25thuyduong.jpg',
    'b5dtt.jpg',
    'c12tongocvan.jpg',
    'nasa.jpg',
    'osaka.jpg',
    'NDT05929-HDR1.jpg',
  ];

  // Bảng băm O(1) ánh xạ tên tệp viết thường -> đường dẫn asset đóng gói sẵn, thay cho vòng lặp tuyến tính trong `build()`.
  static final Map<String, String> _bundledAssetLookup = <String, String>{
    for (final file in _bundledAssetFiles)
      file.toLowerCase(): 'assets/images/$file',
  };

  static final RegExp _anhPattern = RegExp(r'^anh_(\d+)\.jpg$');

  /// Giải thuật tra cứu O(1) đường dẫn ảnh tài nguyên nội bộ từ đường dẫn gốc hoặc tên tệp:
  /// Ưu tiên ánh xạ trực tiếp qua bảng băm `_bundledAssetLookup`, sau đó xử lý bí danh `villa_bien.jpg` / `anh_N.jpg`.
  static String? resolveLocalAsset(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim().replaceAll('\\', '/');
    final lowerTrimmed = trimmed.toLowerCase();
    if (lowerTrimmed.contains('images.unsplash.com') ||
        lowerTrimmed.contains('plus.unsplash.com') ||
        lowerTrimmed.contains('source.unsplash.com')) {
      final hash = trimmed.hashCode.abs();
      final mapped = _bundledAssetFiles[hash % _bundledAssetFiles.length];
      return 'assets/images/$mapped';
    }

    final lastSlash = trimmed.lastIndexOf('/');
    final basename =
        lastSlash >= 0 ? trimmed.substring(lastSlash + 1) : trimmed;
    final lowerBase = basename.toLowerCase();

    final directMatch = _bundledAssetLookup[lowerBase];
    if (directMatch != null) {
      return directMatch;
    }

    if (lowerBase == 'villa_bien.jpg' || lowerBase == 'sample_villa.jpg') {
      return 'assets/images/NDT05929-HDR1.jpg';
    }

    final anhMatch = _anhPattern.firstMatch(lowerBase);
    if (anhMatch != null) {
      final index = (int.tryParse(anhMatch.group(1)!) ?? 1) - 1;
      final mapped =
          _bundledAssetFiles[index.clamp(0, _bundledAssetFiles.length - 1)];
      return 'assets/images/$mapped';
    }

    if (trimmed.startsWith('assets/images/')) {
      return 'assets/images/19tranphu.jpg';
    }

    return null;
  }

  static String resolveNetworkUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final base = AppConfig.apiBaseUrl.endsWith('/')
        ? AppConfig.apiBaseUrl.substring(0, AppConfig.apiBaseUrl.length - 1)
        : AppConfig.apiBaseUrl;
    final path = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return '$base$path';
  }

  /// Giải thuật tính toán kích thước giải mã ảnh vật lý (`cacheWidth`) luôn hữu hạn theo DPR:
  /// - Ưu tiên chiều rộng hữu hạn truyền tường minh; nếu `null` hoặc `double.infinity`, lấy chiều rộng ràng buộc từ `LayoutBuilder`
  ///   hoặc chiều rộng khung nhìn màn hình (`MediaQuery.sizeOf(context).width`) để đảm bảo KHÔNG BAO GIỜ giải mã bitmap 4K gốc trên UI thread.
  static int computeBoundedCacheWidth({
    required double? explicitWidth,
    required double? constrainedWidth,
    required double viewportWidth,
    required double devicePixelRatio,
    int maxPhysicalPx = AppMediaHelper.maxCardDecodeDimensionPx,
  }) {
    final double logicalWidth;
    if (explicitWidth != null && explicitWidth.isFinite && explicitWidth > 0) {
      logicalWidth = explicitWidth;
    } else if (constrainedWidth != null &&
        constrainedWidth.isFinite &&
        constrainedWidth > 0) {
      logicalWidth = constrainedWidth;
    } else if (viewportWidth.isFinite && viewportWidth > 0) {
      logicalWidth = viewportWidth;
    } else {
      logicalWidth = 360.0;
    }
    final safeDpr = devicePixelRatio.isFinite && devicePixelRatio > 0
        ? devicePixelRatio.clamp(1.0, 3.0)
        : 2.0;
    return (logicalWidth * safeDpr).round().clamp(64, maxPhysicalPx);
  }

  @override
  Widget build(BuildContext context) {
    final raw = (imageUrl ?? url)?.trim() ?? '';
    final hasExplicitFiniteWidth =
        width != null && width!.isFinite && width! > 0;

    Widget content;
    if (raw.isEmpty) {
      content = errorWidget ?? _buildPlaceholder();
    } else if (hasExplicitFiniteWidth) {
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
      final viewportW = MediaQuery.maybeSizeOf(context)?.width ?? 390.0;
      final cacheWidth = computeBoundedCacheWidth(
        explicitWidth: width,
        constrainedWidth: null,
        viewportWidth: viewportW,
        devicePixelRatio: dpr,
        maxPhysicalPx: maxDecodeWidthPx,
      );
      content = _buildImageForCacheWidth(context, raw, cacheWidth);
    } else {
      content = LayoutBuilder(
        builder: (context, constraints) {
          final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
          final viewportW = MediaQuery.maybeSizeOf(context)?.width ?? 390.0;
          final constrainedW =
              constraints.hasBoundedWidth && constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : null;
          final cacheWidth = computeBoundedCacheWidth(
            explicitWidth: width,
            constrainedWidth: constrainedW,
            viewportWidth: viewportW,
            devicePixelRatio: dpr,
            maxPhysicalPx: maxDecodeWidthPx,
          );
          return _buildImageForCacheWidth(context, raw, cacheWidth);
        },
      );
    }

    if (borderRadius != null && borderRadius != BorderRadius.zero) {
      return ClipRRect(
        borderRadius: borderRadius!,
        child: content,
      );
    }
    return content;
  }

  Widget _buildImageForCacheWidth(
    BuildContext context,
    String raw,
    int cacheWidth,
  ) {
    final assetPath = resolveLocalAsset(raw);
    if (assetPath != null) {
      return Image.asset(
        assetPath,
        width: width,
        height: height,
        cacheWidth: cacheWidth,
        fit: fit,
        alignment: alignment,
        gaplessPlayback: true,
        filterQuality: FilterQuality.low,
        errorBuilder: (_, __, ___) => errorWidget ?? _buildPlaceholder(),
      );
    }

    final resolvedUrl = resolveNetworkUrl(raw);
    if (!UrlSecurityValidator.isSafeUploadOrMediaUrl(resolvedUrl)) {
      return errorWidget ?? _buildPlaceholder();
    }

    final reduceMotion = AppMotion.isReduceMotionEnabled(context);
    return Image.network(
      resolvedUrl,
      width: width,
      height: height,
      cacheWidth: cacheWidth,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: true,
      filterQuality: FilterQuality.low,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || reduceMotion) {
          return child;
        }
        return AnimatedOpacity(
          opacity: frame == null ? 0.0 : 1.0,
          duration: const Duration(milliseconds: 160),
          curve: AppMotion.appleEaseOut,
          child: child,
        );
      },
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return Container(
          width: width,
          height: height,
          color: AppColors.surfaceMuted,
        );
      },
      errorBuilder: (_, __, ___) {
        final fallback = errorWidget ?? _buildPlaceholder();
        if (kIsWeb) {
          return web_fallback.buildWebHtmlImageFallback(
            url: resolvedUrl,
            fit: fit,
            width: width,
            height: height,
            errorWidget: fallback,
          );
        }
        return fallback;
      },
    );
  }

  Widget _buildPlaceholder() {
    return Container(
      width: width,
      height: height,
      color: AppColors.surfaceMuted,
      alignment: Alignment.center,
      child: const Icon(
        LucideIcons.image,
        size: 28,
        color: AppColors.iconMuted,
      ),
    );
  }
}
