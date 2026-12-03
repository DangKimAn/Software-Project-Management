// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

/// Trigger an immediate file download in the browser on Flutter Web.
Future<bool> downloadCsvBytes(List<int> bytes, String fileName) async {
  return _downloadBytes(bytes, fileName, 'text/csv;charset=utf-8;');
}

/// Trigger an immediate .xlsx download in the browser on Flutter Web.
Future<bool> downloadXlsxBytes(List<int> bytes, String fileName) async {
  return _downloadBytes(
    bytes,
    fileName,
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  );
}

Future<bool> _downloadBytes(
  List<int> bytes,
  String fileName,
  String mimeType,
) async {
  final blob = html.Blob(<dynamic>[bytes], mimeType);
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..setAttribute('download', fileName)
    ..style.display = 'none';
  html.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  html.Url.revokeObjectUrl(url);
  return true;
}

/// Open a print-ready HTML report in a new browser tab to print or Save as PDF.
Future<bool> openPrintReportHtml(
  String htmlContent,
  String fallbackFileName,
) async {
  final blob = html.Blob(<dynamic>[htmlContent], 'text/html;charset=utf-8;');
  final url = html.Url.createObjectUrlFromBlob(blob);
  try {
    html.window.open(url, '_blank');
    Future<void>.delayed(const Duration(seconds: 60), () {
      html.Url.revokeObjectUrl(url);
    });
    return true;
  } catch (_) {
    // Fallback when popups are blocked: download the printable HTML file directly.
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', fallbackFileName)
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    html.Url.revokeObjectUrl(url);
    return true;
  }
}
