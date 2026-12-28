import 'package:url_launcher/url_launcher.dart';

/// Opens [uri] externally on non-web platforms.
Future<bool> launchExternalUrlInCurrentTab(Uri uri) {
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Opens [uri] in an external browser/app on non-web platforms.
Future<bool> launchExternalUrlInNewTab(Uri uri) {
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}
