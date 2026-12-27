import 'package:flutter/material.dart';
import '../../../../shared/widgets/app_image.dart';

/// Standardized chat image frame distinguishing between:
/// 1. Ảnh ngang (Landscape): Frame chuẩn 240 x 160 (tỷ lệ 3:2 / 16:10)
/// 2. Ảnh dọc (Portrait): Frame chuẩn 185 x 245 (tỷ lệ 3:4)
/// All images fit cleanly into their respective uniform frames with smooth rounded corners.
class ChatImageBubble extends StatefulWidget {
  final String imageUrl;
  final BorderRadius borderRadius;
  final VoidCallback onTap;
  final double maxWidth;

  const ChatImageBubble({
    super.key,
    required this.imageUrl,
    required this.borderRadius,
    required this.onTap,
    this.maxWidth = 260,
  });

  /// In-memory cache for resolved orientation to avoid layout recalculation
  static final Map<String, bool> _isLandscapeCache = {};

  @override
  State<ChatImageBubble> createState() => _ChatImageBubbleState();
}

class _ChatImageBubbleState extends State<ChatImageBubble> {
  bool? _isLandscape;
  ImageStream? _imageStream;
  ImageStreamListener? _imageStreamListener;

  @override
  void initState() {
    super.initState();
    _isLandscape = ChatImageBubble._isLandscapeCache[widget.imageUrl];
    if (_isLandscape == null) {
      _resolveDimensions();
    }
  }

  @override
  void didUpdateWidget(covariant ChatImageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _detachImageStream();
      _isLandscape = ChatImageBubble._isLandscapeCache[widget.imageUrl];
      if (_isLandscape == null) {
        _resolveDimensions();
      }
    }
  }

  // Giải thuật tháo gỡ listener khỏi `ImageStream` đang theo dõi để tránh rò rỉ bộ nhớ và `setState` sai ảnh khi widget bị hủy hoặc tái sử dụng.
  void _detachImageStream() {
    final stream = _imageStream;
    final listener = _imageStreamListener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _imageStream = null;
    _imageStreamListener = null;
  }

  @override
  void dispose() {
    _detachImageStream();
    super.dispose();
  }

  void _resolveDimensions() {
    _detachImageStream();
    final raw = widget.imageUrl.trim();
    if (raw.isEmpty) {
      _isLandscape = true;
      return;
    }

    final assetPath = AppImage.resolveLocalAsset(raw);
    final ImageProvider provider = assetPath != null
        ? AssetImage(assetPath) as ImageProvider
        : NetworkImage(AppImage.resolveNetworkUrl(raw)) as ImageProvider;

    final stream = provider.resolve(const ImageConfiguration());
    final targetUrl = widget.imageUrl;
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        final w = info.image.width;
        final h = info.image.height;
        final isLandscape = w >= h;
        ChatImageBubble._isLandscapeCache[targetUrl] = isLandscape;
        stream.removeListener(listener);
        if (_imageStreamListener == listener) {
          _imageStream = null;
          _imageStreamListener = null;
        }
        if (mounted && widget.imageUrl == targetUrl) {
          setState(() {
            _isLandscape = isLandscape;
          });
        }
      },
      onError: (dynamic error, StackTrace? stackTrace) {
        stream.removeListener(listener);
        if (_imageStreamListener == listener) {
          _imageStream = null;
          _imageStreamListener = null;
        }
        if (mounted && widget.imageUrl == targetUrl) {
          setState(() {
            _isLandscape = true;
          });
        }
      },
    );
    _imageStream = stream;
    _imageStreamListener = listener;
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) {
    final isLandscape = _isLandscape ?? true;

    // Standardized frame dimensions
    // Ảnh ngang: width 240, height 160
    // Ảnh dọc: width 185, height 245
    final double targetWidth = isLandscape
        ? widget.maxWidth.clamp(200.0, 240.0)
        : widget.maxWidth.clamp(160.0, 185.0);

    final double targetHeight = isLandscape ? 160.0 : 245.0;

    return GestureDetector(
      onTap: widget.onTap,
      child: ClipRRect(
        borderRadius: widget.borderRadius,
        child: Container(
          width: targetWidth,
          height: targetHeight,
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: widget.borderRadius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: AppImage(
            url: widget.imageUrl,
            width: targetWidth,
            height: targetHeight,
            fit: BoxFit.cover,
          ),
        ),
      ),
    );
  }
}
