import 'dart:convert';
import 'dart:typed_data';

import 'excel_export_platform_stub.dart'
    if (dart.library.html) 'excel_export_platform_web.dart' as platform;

/// Escape a single CSV cell per RFC 4180.
String escapeCsvField(String value) {
  final normalized = value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (normalized.contains(',') ||
      normalized.contains('"') ||
      normalized.contains('\n')) {
    return '"${normalized.replaceAll('"', '""')}"';
  }
  return normalized;
}

/// Giải thuật xây dựng luồng byte CSV kèm UTF-8 BOM dưới dạng `Uint8List` chuẩn
/// để Web Blob không chuyển mảng byte thành chuỗi ngăn cách dấu phẩy và Excel mở đúng dấu tiếng Việt.
Uint8List buildBookingsCsvBytes(List<List<String>> rows) {
  final buffer = StringBuffer();
  for (final row in rows) {
    buffer.writeln(row.map(escapeCsvField).join(','));
  }
  return Uint8List.fromList(
      <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(buffer.toString())]);
}

/// Trigger browser/platform download for exported Excel-compatible CSV data.
Future<bool> exportCsvFile({
  required List<List<String>> rows,
  required String fileName,
}) {
  final bytes = buildBookingsCsvBytes(rows);
  return platform.downloadCsvBytes(bytes, fileName);
}

/// Tải xuống tệp PDF nhị phân đã lấy qua kênh xác thực Header (ví dụ Giấy phép KD KYC) trên trình duyệt Web.
Future<bool> exportPdfBytesFile({
  required Uint8List bytes,
  required String fileName,
}) {
  return platform.downloadPdfBytes(bytes, fileName);
}

/// Structured row model for standard booking Excel (.xlsx) export.
class BookingExcelRow {
  const BookingExcelRow({
    required this.bookingCode,
    required this.guestName,
    required this.guestPhone,
    required this.guestEmail,
    required this.listingTitle,
    required this.checkInDate,
    required this.checkOutDate,
    required this.nights,
    required this.guestCount,
    required this.totalAmount,
    required this.statusLabel,
    required this.note,
  });

  final String bookingCode;
  final String guestName;
  final String guestPhone;
  final String guestEmail;
  final String listingTitle;
  final String checkInDate;
  final String checkOutDate;
  final int? nights;
  final int? guestCount;
  final num totalAmount;
  final String statusLabel;
  final String note;
}

/// Trigger browser/platform download for a standard .xlsx booking report.
Future<bool> exportBookingsXlsxFile({
  required List<BookingExcelRow> rows,
  required String exportedAt,
  required String fileName,
  String title = 'DANH SÁCH ĐƠN ĐẶT PHÒNG - THE PALM VILLA',
  String? filterSummary,
}) {
  final bytes = buildBookingsXlsxBytes(
    rows: rows,
    exportedAt: exportedAt,
    title: title,
    filterSummary: filterSummary,
  );
  return platform.downloadXlsxBytes(bytes, fileName);
}

String _escapeXml(String input) {
  final cleaned = input.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
  return cleaned
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

String _colLetter(int zeroBasedIndex) {
  var n = zeroBasedIndex;
  final chars = <String>[];
  while (n >= 0) {
    chars.add(String.fromCharCode(65 + (n % 26)));
    n = (n ~/ 26) - 1;
  }
  return chars.reversed.join();
}

String _cellRef(int colIndex, int rowNumber) =>
    '${_colLetter(colIndex)}$rowNumber';

String _inlineStrCell(int colIndex, int rowNumber, String value, int style) {
  return '<c r="${_cellRef(colIndex, rowNumber)}" t="inlineStr" s="$style">'
      '<is><t xml:space="preserve">${_escapeXml(value)}</t></is></c>';
}

String _numCell(int colIndex, int rowNumber, num value, int style) {
  return '<c r="${_cellRef(colIndex, rowNumber)}" s="$style"><v>$value</v></c>';
}

String _formulaCell(
  int colIndex,
  int rowNumber,
  String formula,
  int style, {
  num? cachedValue,
}) {
  final valTag = cachedValue != null ? '<v>$cachedValue</v>' : '';
  return '<c r="${_cellRef(colIndex, rowNumber)}" s="$style">'
      '<f>$formula</f>$valTag</c>';
}

/// Build a spec-compliant .xlsx (OOXML) workbook for booking exports.
List<int> buildBookingsXlsxBytes({
  required List<BookingExcelRow> rows,
  required String exportedAt,
  String title = 'DANH SÁCH ĐƠN ĐẶT PHÒNG - THE PALM VILLA',
  String? filterSummary,
}) {
  final totalAmountSum = rows.fold<num>(0, (sum, r) => sum + r.totalAmount);
  final subtitleParts = <String>[
    'Ngày xuất: $exportedAt',
    'Tổng số đơn: ${rows.length}',
    if (filterSummary != null && filterSummary.trim().isNotEmpty)
      'Bộ lọc: ${filterSummary.trim()}',
  ];
  final subtitle = subtitleParts.join('   •   ');

  const headers = <String>[
    'STT',
    'Mã đơn',
    'Khách hàng',
    'Số điện thoại',
    'Email',
    'Chỗ nghỉ',
    'Nhận phòng',
    'Trả phòng',
    'Số đêm',
    'Số khách',
    'Tổng tiền (VNĐ)',
    'Trạng thái',
    'Ghi chú',
  ];
  const colWidths = <double>[
    6,
    15,
    24,
    16,
    26,
    30,
    14,
    14,
    10,
    10,
    19,
    18,
    28,
  ];

  final sheetBuf = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write(
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
    )
    ..write(
      '<sheetViews><sheetView workbookViewId="0">'
      '<pane ySplit="4" topLeftCell="A5" activePane="bottomLeft" state="frozen"/>'
      '</sheetView></sheetViews>',
    )
    ..write('<sheetFormatPr defaultRowHeight="22"/>')
    ..write('<cols>');
  for (var i = 0; i < colWidths.length; i++) {
    sheetBuf.write(
      '<col min="${i + 1}" max="${i + 1}" width="${colWidths[i]}" customWidth="1"/>',
    );
  }
  sheetBuf.write('</cols><sheetData>');

  // Row 1: Title banner
  sheetBuf.write('<row r="1" ht="30" customHeight="1">');
  sheetBuf.write(_inlineStrCell(0, 1, title, 1));
  for (var c = 1; c < headers.length; c++) {
    sheetBuf.write('<c r="${_cellRef(c, 1)}" s="1"/>');
  }
  sheetBuf.write('</row>');

  // Row 2: Subtitle / metadata
  sheetBuf.write('<row r="2" ht="22" customHeight="1">');
  sheetBuf.write(_inlineStrCell(0, 2, subtitle, 2));
  for (var c = 1; c < headers.length; c++) {
    sheetBuf.write('<c r="${_cellRef(c, 2)}" s="2"/>');
  }
  sheetBuf.write('</row>');

  // Row 3: Spacer
  sheetBuf.write('<row r="3" ht="10" customHeight="1"/>');

  // Row 4: Table header
  sheetBuf.write('<row r="4" ht="28" customHeight="1">');
  for (var c = 0; c < headers.length; c++) {
    sheetBuf.write(_inlineStrCell(c, 4, headers[c], 3));
  }
  sheetBuf.write('</row>');

  // Data rows (5 .. 4 + rows.length)
  for (var i = 0; i < rows.length; i++) {
    final rowNum = 5 + i;
    final r = rows[i];
    final zebra = i.isOdd;
    final sLeft = zebra ? 8 : 4;
    final sCenter = zebra ? 9 : 5;
    final sMoney = zebra ? 10 : 6;
    final sInt = zebra ? 11 : 7;

    sheetBuf
      ..write('<row r="$rowNum" ht="24" customHeight="1">')
      ..write(_numCell(0, rowNum, i + 1, sInt))
      ..write(_inlineStrCell(1, rowNum, r.bookingCode, sCenter))
      ..write(_inlineStrCell(2, rowNum, r.guestName, sLeft))
      ..write(_inlineStrCell(3, rowNum, r.guestPhone, sCenter))
      ..write(_inlineStrCell(4, rowNum, r.guestEmail, sLeft))
      ..write(_inlineStrCell(5, rowNum, r.listingTitle, sLeft))
      ..write(_inlineStrCell(6, rowNum, r.checkInDate, sCenter))
      ..write(_inlineStrCell(7, rowNum, r.checkOutDate, sCenter))
      ..write(
        r.nights != null
            ? _numCell(8, rowNum, r.nights!, sInt)
            : _inlineStrCell(8, rowNum, '—', sCenter),
      )
      ..write(
        r.guestCount != null
            ? _numCell(9, rowNum, r.guestCount!, sInt)
            : _inlineStrCell(9, rowNum, '—', sCenter),
      )
      ..write(_numCell(10, rowNum, r.totalAmount, sMoney))
      ..write(_inlineStrCell(11, rowNum, r.statusLabel, sCenter))
      ..write(_inlineStrCell(12, rowNum, r.note, sLeft))
      ..write('</row>');
  }

  // Summary / Total row
  final totalRowNum = 5 + rows.length;
  const firstDataRow = 5;
  final lastDataRow = rows.isEmpty ? 5 : 4 + rows.length;
  sheetBuf.write('<row r="$totalRowNum" ht="26" customHeight="1">');
  sheetBuf.write(_inlineStrCell(0, totalRowNum, 'TỔNG CỘNG', 12));
  for (var c = 1; c <= 9; c++) {
    sheetBuf.write('<c r="${_cellRef(c, totalRowNum)}" s="12"/>');
  }
  sheetBuf.write(
    rows.isEmpty
        ? _numCell(10, totalRowNum, 0, 13)
        : _formulaCell(
            10,
            totalRowNum,
            'SUM(K$firstDataRow:K$lastDataRow)',
            13,
            cachedValue: totalAmountSum,
          ),
  );
  sheetBuf.write(
    _inlineStrCell(11, totalRowNum, '${rows.length} đơn', 14),
  );
  sheetBuf.write('<c r="${_cellRef(12, totalRowNum)}" s="14"/>');
  sheetBuf.write('</row>');

  sheetBuf
    ..write('</sheetData>')
    ..write('<autoFilter ref="A4:M4"/>')
    ..write('<mergeCells count="3">')
    ..write('<mergeCell ref="A1:M1"/>')
    ..write('<mergeCell ref="A2:M2"/>')
    ..write('<mergeCell ref="A$totalRowNum:J$totalRowNum"/>')
    ..write('</mergeCells>')
    ..write('</worksheet>');

  const contentTypesXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '</Types>';

  const rootRelsXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  const workbookXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets><sheet name="Danh sách đặt phòng" sheetId="1" r:id="rId1"/></sheets>'
      '</workbook>';

  const workbookRelsXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';

  const stylesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<numFmts count="1">'
      '<numFmt numFmtId="164" formatCode="#,##0"/>'
      '</numFmts>'
      '<fonts count="5">'
      '<font><sz val="11"/><color rgb="FF111827"/><name val="Calibri"/></font>'
      '<font><b/><sz val="14"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
      '<font><i/><sz val="10"/><color rgb="FF4B5563"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><color rgb="FF111827"/><name val="Calibri"/></font>'
      '</fonts>'
      '<fills count="6">'
      '<fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FF0F766E"/></patternFill></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFF0FDFA"/></patternFill></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FF111827"/></patternFill></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFF9FAFB"/></patternFill></fill>'
      '</fills>'
      '<borders count="3">'
      '<border><left/><right/><top/><bottom/><diagonal/></border>'
      '<border>'
      '<left style="thin"><color rgb="FFE5E7EB"/></left>'
      '<right style="thin"><color rgb="FFE5E7EB"/></right>'
      '<top style="thin"><color rgb="FFE5E7EB"/></top>'
      '<bottom style="thin"><color rgb="FFE5E7EB"/></bottom>'
      '<diagonal/>'
      '</border>'
      '<border>'
      '<left style="thin"><color rgb="FFD1D5DB"/></left>'
      '<right style="thin"><color rgb="FFD1D5DB"/></right>'
      '<top style="thin"><color rgb="FFD1D5DB"/></top>'
      '<bottom style="thin"><color rgb="FFD1D5DB"/></bottom>'
      '<diagonal/>'
      '</border>'
      '</borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="15">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      '<xf numFmtId="0" fontId="2" fillId="3" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>'
      '<xf numFmtId="0" fontId="3" fillId="4" borderId="2" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      '<xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      '<xf numFmtId="0" fontId="0" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>'
      '<xf numFmtId="0" fontId="0" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      '<xf numFmtId="164" fontId="0" fillId="5" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>'
      '<xf numFmtId="0" fontId="0" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      '<xf numFmtId="0" fontId="4" fillId="3" borderId="2" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>'
      '<xf numFmtId="164" fontId="4" fillId="3" borderId="2" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>'
      '<xf numFmtId="0" fontId="4" fillId="3" borderId="2" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      '</cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '</styleSheet>';

  return _buildZipStoreArchive({
    '[Content_Types].xml': utf8.encode(contentTypesXml),
    '_rels/.rels': utf8.encode(rootRelsXml),
    'xl/workbook.xml': utf8.encode(workbookXml),
    'xl/_rels/workbook.xml.rels': utf8.encode(workbookRelsXml),
    'xl/styles.xml': utf8.encode(stylesXml),
    'xl/worksheets/sheet1.xml': utf8.encode(sheetBuf.toString()),
  });
}

/// Build a valid OOXML `.xlsx` archive for the host revenue & top-villa report.
List<int> buildRevenueReportXlsxBytes({
  required String hostName,
  required String periodLabel,
  required String exportedAt,
  required List<({String label, String value, String note})> kpis,
  required List<({String name, String revenueText, int sharePercent})>
      topVillas,
  List<({String label, String grossText, String hostText, String bookingsText})>
      seriesRows = const [],
}) {
  final allRows = buildRevenueReportCsvRows(
    hostName: hostName,
    periodLabel: periodLabel,
    exportedAt: exportedAt,
    kpis: kpis,
    topVillas: topVillas,
    seriesRows: seriesRows,
  );

  const colWidths = <double>[34, 24, 26, 14];
  final sheetBuf = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write(
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
    )
    ..write('<sheetFormatPr defaultRowHeight="22"/>')
    ..write('<cols>');
  for (var i = 0; i < colWidths.length; i++) {
    sheetBuf.write(
      '<col min="${i + 1}" max="${i + 1}" width="${colWidths[i]}" customWidth="1"/>',
    );
  }
  sheetBuf.write('</cols><sheetData>');

  for (var idx = 0; idx < allRows.length; idx++) {
    final rowNum = idx + 1;
    final row = allRows[idx];
    if (row.isEmpty) {
      sheetBuf.write('<row r="$rowNum" ht="12" customHeight="1"/>');
      continue;
    }
    final isTitle = idx == 0;
    final isHeader = row.length >= 3 &&
        (row.first == 'CHỈ SỐ TỔNG QUAN' ||
            row.first == 'TOP DOANH THU BIỆT THỰ' ||
            row.first == 'CHI TIẾT THEO MỐC THỜI GIAN');
    final styleIdx = isTitle ? 1 : (isHeader ? 3 : 4);
    final height = isTitle ? 28 : (isHeader ? 24 : 22);
    sheetBuf.write('<row r="$rowNum" ht="$height" customHeight="1">');
    for (var col = 0; col < row.length; col++) {
      sheetBuf.write(_inlineStrCell(col, rowNum, row[col], styleIdx));
    }
    sheetBuf.write('</row>');
  }

  sheetBuf
    ..write('</sheetData>')
    ..write('<mergeCells count="1"><mergeCell ref="A1:D1"/></mergeCells>')
    ..write('</worksheet>');

  const contentTypesXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '</Types>';

  const rootRelsXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  const workbookXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets><sheet name="Báo cáo doanh thu" sheetId="1" r:id="rId1"/></sheets>'
      '</workbook>';

  const workbookRelsXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';

  const stylesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="5">'
      '<font><sz val="11"/><color rgb="FF111827"/><name val="Calibri"/></font>'
      '<font><b/><sz val="14"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
      '<font><i/><sz val="10"/><color rgb="FF4B5563"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><color rgb="FF111827"/><name val="Calibri"/></font>'
      '</fonts>'
      '<fills count="4">'
      '<fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FF0F766E"/></patternFill></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FF111827"/></patternFill></fill>'
      '</fills>'
      '<borders count="2">'
      '<border><left/><right/><top/><bottom/><diagonal/></border>'
      '<border>'
      '<left style="thin"><color rgb="FFE5E7EB"/></left>'
      '<right style="thin"><color rgb="FFE5E7EB"/></right>'
      '<top style="thin"><color rgb="FFE5E7EB"/></top>'
      '<bottom style="thin"><color rgb="FFE5E7EB"/></bottom>'
      '<diagonal/>'
      '</border>'
      '</borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="5">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>'
      '<xf numFmtId="0" fontId="3" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>'
      '</cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '</styleSheet>';

  return _buildZipStoreArchive({
    '[Content_Types].xml': utf8.encode(contentTypesXml),
    '_rels/.rels': utf8.encode(rootRelsXml),
    'xl/workbook.xml': utf8.encode(workbookXml),
    'xl/_rels/workbook.xml.rels': utf8.encode(workbookRelsXml),
    'xl/styles.xml': utf8.encode(stylesXml),
    'xl/worksheets/sheet1.xml': utf8.encode(sheetBuf.toString()),
  });
}

/// Trigger browser/platform download for the revenue report `.xlsx` file.
Future<bool> exportRevenueReportXlsxFile({
  required String hostName,
  required String periodLabel,
  required String exportedAt,
  required List<({String label, String value, String note})> kpis,
  required List<({String name, String revenueText, int sharePercent})>
      topVillas,
  List<({String label, String grossText, String hostText, String bookingsText})>
      seriesRows = const [],
  required String fileName,
}) {
  final bytes = buildRevenueReportXlsxBytes(
    hostName: hostName,
    periodLabel: periodLabel,
    exportedAt: exportedAt,
    kpis: kpis,
    topVillas: topVillas,
    seriesRows: seriesRows,
  );
  return platform.downloadXlsxBytes(bytes, fileName);
}

int _crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte;
    for (var j = 0; j < 8; j++) {
      final mask = -(crc & 1);
      crc = (crc >> 1) ^ (0xEDB88320 & mask);
    }
  }
  return (~crc) & 0xFFFFFFFF;
}

List<int> _buildZipStoreArchive(Map<String, List<int>> files) {
  final out = BytesBuilder(copy: false);
  final centralDir = BytesBuilder(copy: false);
  var offset = 0;

  for (final entry in files.entries) {
    final nameBytes = utf8.encode(entry.key);
    final data = entry.value;
    final crc = _crc32(data);
    final size = data.length;

    // Local file header (30 bytes + name)
    final local = ByteData(30);
    local.setUint32(0, 0x04034B50, Endian.little);
    local.setUint16(4, 20, Endian.little); // version needed
    local.setUint16(6, 0x0800, Endian.little); // UTF-8 filename flag
    local.setUint16(8, 0, Endian.little); // compression: STORE
    local.setUint16(10, 0, Endian.little); // mod time
    local.setUint16(12, 0x5421, Endian.little); // mod date
    local.setUint32(14, crc, Endian.little);
    local.setUint32(18, size, Endian.little);
    local.setUint32(22, size, Endian.little);
    local.setUint16(26, nameBytes.length, Endian.little);
    local.setUint16(28, 0, Endian.little); // extra len

    out
      ..add(local.buffer.asUint8List())
      ..add(nameBytes)
      ..add(data);

    // Central directory header (46 bytes + name)
    final cd = ByteData(46);
    cd.setUint32(0, 0x02014B50, Endian.little);
    cd.setUint16(4, 20, Endian.little); // version made by
    cd.setUint16(6, 20, Endian.little); // version needed
    cd.setUint16(8, 0x0800, Endian.little); // UTF-8 filename flag
    cd.setUint16(10, 0, Endian.little); // compression: STORE
    cd.setUint16(12, 0, Endian.little);
    cd.setUint16(14, 0x5421, Endian.little);
    cd.setUint32(16, crc, Endian.little);
    cd.setUint32(20, size, Endian.little);
    cd.setUint32(24, size, Endian.little);
    cd.setUint16(28, nameBytes.length, Endian.little);
    cd.setUint16(30, 0, Endian.little);
    cd.setUint16(32, 0, Endian.little);
    cd.setUint16(34, 0, Endian.little);
    cd.setUint16(36, 0, Endian.little);
    cd.setUint32(38, 0, Endian.little);
    cd.setUint32(42, offset, Endian.little);

    centralDir
      ..add(cd.buffer.asUint8List())
      ..add(nameBytes);

    offset += 30 + nameBytes.length + size;
  }

  final cdBytes = centralDir.toBytes();
  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054B50, Endian.little);
  eocd.setUint16(4, 0, Endian.little);
  eocd.setUint16(6, 0, Endian.little);
  eocd.setUint16(8, files.length, Endian.little);
  eocd.setUint16(10, files.length, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, offset, Endian.little);
  eocd.setUint16(20, 0, Endian.little);

  out
    ..add(cdBytes)
    ..add(eocd.buffer.asUint8List());

  return out.toBytes();
}

/// Open a print-ready HTML report on Web so the user can Print or Save as PDF.
Future<bool> exportReportPdfHtml({
  required String htmlContent,
  required String fallbackFileName,
}) {
  return platform.openPrintReportHtml(htmlContent, fallbackFileName);
}

/// Build structured CSV rows for the host revenue & top-villa report.
List<List<String>> buildRevenueReportCsvRows({
  required String hostName,
  required String periodLabel,
  required String exportedAt,
  required List<({String label, String value, String note})> kpis,
  required List<({String name, String revenueText, int sharePercent})>
      topVillas,
  List<({String label, String grossText, String hostText, String bookingsText})>
      seriesRows = const [],
}) {
  final rows = <List<String>>[
    ['BÁO CÁO DOANH THU - THE PALM VILLA'],
    ['Chủ nhà (Host)', hostName],
    ['Kỳ báo cáo', periodLabel],
    ['Ngày xuất', exportedAt],
    const [],
    ['CHỈ SỐ TỔNG QUAN', 'GIÁ TRỊ', 'GHI CHÚ'],
    ...kpis.map((k) => [k.label, k.value, k.note]),
    const [],
    ['TOP DOANH THU BIỆT THỰ', 'DOANH THU', 'TỶ TRỌNG'],
    ...topVillas.map((v) => [v.name, v.revenueText, '${v.sharePercent}%']),
  ];

  if (seriesRows.isNotEmpty) {
    rows
      ..add(const [])
      ..add([
        'CHI TIẾT THEO MỐC THỜI GIAN',
        'DOANH THU GỘP',
        'THỰC NHẬN',
        'SỐ ĐƠN'
      ])
      ..addAll(seriesRows.map(
        (s) => [s.label, s.grossText, s.hostText, s.bookingsText],
      ));
  }
  return rows;
}

/// Build a clean, print-ready A4 HTML document for browser PDF export.
String buildRevenueReportPrintHtml({
  required String hostName,
  required String periodLabel,
  required String exportedAt,
  required List<({String label, String value, String note})> kpis,
  required List<({String name, String revenueText, int sharePercent})>
      topVillas,
  List<({String label, String grossText, String hostText, String bookingsText})>
      seriesRows = const [],
}) {
  const esc = HtmlEscape();
  final kpiCards = kpis.map((k) {
    return '''
      <div class="kpi-card">
        <div class="kpi-label">${esc.convert(k.label)}</div>
        <div class="kpi-value">${esc.convert(k.value)}</div>
        <div class="kpi-note">${esc.convert(k.note)}</div>
      </div>''';
  }).join('\n');

  final villaRows = topVillas.map((v) {
    return '''
      <tr>
        <td>${esc.convert(v.name)}</td>
        <td class="num">${esc.convert(v.revenueText)}</td>
        <td class="num">${v.sharePercent}%</td>
      </tr>''';
  }).join('\n');

  final seriesSection = seriesRows.isEmpty
      ? ''
      : '''
    <h2>Chi tiết theo mốc thời gian</h2>
    <table>
      <thead>
        <tr>
          <th>Mốc thời gian</th>
          <th class="num">Doanh thu gộp</th>
          <th class="num">Thực nhận</th>
          <th class="num">Số đơn</th>
        </tr>
      </thead>
      <tbody>
        ${seriesRows.map((s) => '''
        <tr>
          <td>${esc.convert(s.label)}</td>
          <td class="num">${esc.convert(s.grossText)}</td>
          <td class="num">${esc.convert(s.hostText)}</td>
          <td class="num">${esc.convert(s.bookingsText)}</td>
        </tr>''').join('\n')}
      </tbody>
    </table>''';

  return '''<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8" />
  <title>Báo cáo doanh thu - The Palm Villa</title>
  <style>
    * { box-sizing: border-box; }
    @page {
      size: A4;
      margin: 0;
    }
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Arial, sans-serif;
      color: #000000;
      margin: 0;
      padding: 32px;
      background: #f9fafb;
    }
    .sheet {
      max-width: 860px;
      margin: 0 auto;
      background: #ffffff;
      border-radius: 16px;
      padding: 32px;
      box-shadow: 0 4px 24px rgba(0, 0, 0, 0.06);
    }
    .header {
      display: flex;
      justify-content: space-between;
      align-items: flex-start;
      border-bottom: 1px solid #d1d5db;
      padding-bottom: 16px;
      margin-bottom: 24px;
    }
    h1 { font-size: 22px; margin: 0 0 8px; color: #000000; }
    .meta { font-size: 13px; color: #000000; line-height: 1.55; }
    .print-btn {
      background: #111827;
      color: #ffffff;
      border: none;
      border-radius: 999px;
      padding: 10px 18px;
      font-size: 13px;
      font-weight: 600;
      cursor: pointer;
    }
    .kpi-grid {
      display: grid;
      grid-template-columns: repeat(2, 1fr);
      gap: 14px;
      margin-bottom: 24px;
    }
    .kpi-card {
      border: 1px solid #d1d5db;
      border-radius: 12px;
      padding: 14px 16px;
    }
    .kpi-label { font-size: 11px; text-transform: uppercase; color: #000000; font-weight: 700; }
    .kpi-value { font-size: 20px; font-weight: 800; margin: 6px 0 4px; color: #000000; }
    .kpi-note { font-size: 12px; color: #000000; font-weight: 500; }
    h2 { font-size: 16px; margin: 24px 0 12px; color: #000000; }
    table { width: 100%; border-collapse: collapse; font-size: 13px; color: #000000; }
    th, td { padding: 10px 12px; border-bottom: 1px solid #d1d5db; text-align: left; color: #000000; }
    th { background: #f3f4f6; font-weight: 700; }
    td.num, th.num { text-align: right; }
    @media print {
      body { background: #ffffff; padding: 14mm 16mm; }
      .sheet { box-shadow: none; padding: 0; max-width: none; border-radius: 0; }
      .print-btn { display: none; }
    }
  </style>
</head>
<body>
  <div class="sheet">
    <div class="header">
      <div>
        <h1>Báo cáo Doanh thu &amp; Hiệu suất Biệt thự</h1>
        <div class="meta">Chủ nhà (Host): ${esc.convert(hostName)}</div>
        <div class="meta">Kỳ báo cáo: ${esc.convert(periodLabel)}</div>
        <div class="meta">Ngày xuất: ${esc.convert(exportedAt)}</div>
      </div>
      <button class="print-btn" onclick="window.print()">In / Lưu PDF</button>
    </div>
    <div class="kpi-grid">
      $kpiCards
    </div>
    <h2>Top doanh thu biệt thự</h2>
    <table>
      <thead>
        <tr>
          <th>Biệt thự / Căn hộ</th>
          <th class="num">Doanh thu</th>
          <th class="num">Tỷ trọng</th>
        </tr>
      </thead>
      <tbody>
        $villaRows
      </tbody>
    </table>
    $seriesSection
  </div>
  <script>
    window.addEventListener('load', function () {
      setTimeout(function () { window.print(); }, 250);
    });
  </script>
</body>
</html>''';
}
