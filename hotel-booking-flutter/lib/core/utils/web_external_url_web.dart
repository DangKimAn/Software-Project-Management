// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

/// Redirects the current browser tab directly to [uri].
///
/// Using `window.location.assign` avoids browser popup blockers when called
/// after an `await` (for example after `POST /api/payments`), and avoids
/// `url_launcher_web`'s `window.open(..., 'noopener,noreferrer')` which forces
/// a popup even for `_self`.
Future<bool> launchExternalUrlInCurrentTab(Uri uri) async {
  html.window.location.assign(uri.toString());
  return true;
}

/// Opens [uri] in a new browser tab using a real anchor click.
Future<bool> launchExternalUrlInNewTab(Uri uri) async {
  final anchor = html.AnchorElement(href: uri.toString())
    ..target = '_blank'
    ..rel = 'noopener noreferrer'
    ..style.display = 'none';
  html.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  return true;
}
