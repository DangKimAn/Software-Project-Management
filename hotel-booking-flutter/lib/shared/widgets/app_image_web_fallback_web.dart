// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';

int _webImgViewSeq = 0;

/// Renders a native HTML `<img>` element on Flutter Web when CanvasKit `Image.network`
/// is blocked by missing CORS headers on external buckets (e.g., Cloudflare R2).
Widget buildWebHtmlImageFallback({
  required String url,
  required BoxFit fit,
  double? width,
  double? height,
  required Widget errorWidget,
}) {
  return _WebHtmlImageFallback(
    url: url,
    fit: fit,
    width: width,
    height: height,
    errorWidget: errorWidget,
  );
}

class _WebHtmlImageFallback extends StatefulWidget {
  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget errorWidget;

  const _WebHtmlImageFallback({
    required this.url,
    required this.fit,
    this.width,
    this.height,
    required this.errorWidget,
  });

  @override
  State<_WebHtmlImageFallback> createState() => _WebHtmlImageFallbackState();
}

class _WebHtmlImageFallbackState extends State<_WebHtmlImageFallback> {
  late String _viewType;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _registerView();
  }

  @override
  void didUpdateWidget(covariant _WebHtmlImageFallback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.fit != widget.fit) {
      _failed = false;
      _registerView();
    }
  }

  String _toCssObjectFit(BoxFit fit) {
    return switch (fit) {
      BoxFit.contain => 'contain',
      BoxFit.fill => 'fill',
      BoxFit.fitWidth => 'scale-down',
      BoxFit.fitHeight => 'scale-down',
      BoxFit.none => 'none',
      BoxFit.scaleDown => 'scale-down',
      BoxFit.cover => 'cover',
    };
  }

  void _registerView() {
    _viewType = 'app-web-img-${_webImgViewSeq++}';
    final targetUrl = widget.url;
    final objectFit = _toCssObjectFit(widget.fit);
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int _) {
      final img = html.ImageElement()
        ..src = targetUrl
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.objectFit = objectFit
        ..style.display = 'block'
        ..style.pointerEvents = 'none';
      img.onError.listen((_) {
        if (mounted) {
          setState(() => _failed = true);
        }
      });
      return img;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return widget.errorWidget;
    }
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: IgnorePointer(
        child: HtmlElementView(viewType: _viewType),
      ),
    );
  }
}
