import 'package:flutter/widgets.dart';

/// Non-web stub: directly renders [errorWidget] when network image loading fails.
Widget buildWebHtmlImageFallback({
  required String url,
  required BoxFit fit,
  double? width,
  double? height,
  required Widget errorWidget,
}) {
  return errorWidget;
}
