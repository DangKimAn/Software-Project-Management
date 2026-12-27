// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:typed_data';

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

/// Tải xuống hoặc mở tệp PDF nhị phân trên Flutter Web từ `Uint8List` đã xác thực qua Header.
Future<bool> downloadPdfBytes(List<int> bytes, String fileName) async {
  return _downloadBytes(bytes, fileName, 'application/pdf');
}

// Giải thuật tải tệp nhị phân an toàn trên trình duyệt Web:
// Ép `bytes` thành `Uint8List` trước khi đưa vào `html.Blob` (tránh JS stringify `List<int>` thành "239,187,191,...")
// và trì hoãn `revokeObjectUrl` 2 giây để Safari/Firefox kịp hoàn tất khởi tạo lượt tải.
Future<bool> _downloadBytes(
  List<int> bytes,
  String fileName,
  String mimeType,
) async {
  final typedBytes = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final blob = html.Blob(<dynamic>[typedBytes], mimeType);
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..setAttribute('download', fileName)
    ..style.display = 'none';
  html.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  Future<void>.delayed(const Duration(seconds: 2), () {
    html.Url.revokeObjectUrl(url);
  });
  return true;
}

// Giải thuật mở bản báo cáo HTML để in/lưu PDF với dự phòng tự động tải tệp khi trình duyệt chặn popup (`win == null`).
/// Open a print-ready HTML report in a new browser tab to print or Save as PDF.
Future<bool> openPrintReportHtml(
  String htmlContent,
  String fallbackFileName,
) async {
  final blob = html.Blob(<dynamic>[htmlContent], 'text/html;charset=utf-8;');
  final url = html.Url.createObjectUrlFromBlob(blob);
  try {
    final dynamic win = html.window.open(url, '_blank');
    if (win != null) {
      Future<void>.delayed(const Duration(seconds: 60), () {
        html.Url.revokeObjectUrl(url);
      });
      return true;
    }
  } catch (_) {
    // Rơi xuống nhánh tải trực tiếp bên dưới nếu trình duyệt chặn cửa sổ bật lên.
  }

  final anchor = html.AnchorElement(href: url)
    ..setAttribute('download', fallbackFileName)
    ..style.display = 'none';
  html.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  Future<void>.delayed(const Duration(seconds: 2), () {
    html.Url.revokeObjectUrl(url);
  });
  return true;
}
