import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hotel_booking_flutter/features/host/presentation/utils/excel_export_helper.dart';

void main() {
  group('excel_export_helper', () {
    test(
        'buildRevenueReportCsvRows produces UTF-8 BOM CSV with KPIs and top villas',
        () {
      final rows = buildRevenueReportCsvRows(
        hostName: 'Nguyễn Văn A',
        periodLabel: 'Năm 2026',
        exportedAt: '27/11/2026 14:50',
        kpis: const [
          (
            label: 'Doanh thu thực nhận',
            value: '68.880.000 ₫',
            note: '+24% so với tháng trước',
          ),
        ],
        topVillas: const [
          (
            name: 'Palm Riverside Villa',
            revenueText: '45.2 Tr',
            sharePercent: 65
          ),
        ],
        seriesRows: const [
          (
            label: '11/2026',
            grossText: '80.000.000 ₫',
            hostText: '68.880.000 ₫',
            bookingsText: '12',
          ),
        ],
      );

      final bytes = buildBookingsCsvBytes(rows);
      expect(bytes.take(3), equals([0xEF, 0xBB, 0xBF]));

      final decoded = utf8.decode(bytes.sublist(3));
      expect(decoded, contains('BÁO CÁO DOANH THU - THE PALM VILLA'));
      expect(decoded, contains('Chủ nhà (Host),Nguyễn Văn A'));
      expect(decoded,
          contains('Doanh thu thực nhận,68.880.000 ₫,+24% so với tháng trước'));
      expect(decoded, contains('Palm Riverside Villa,45.2 Tr,65%'));
      expect(decoded, contains('11/2026,80.000.000 ₫,68.880.000 ₫,12'));
    });

    test(
        'buildRevenueReportPrintHtml renders printable HTML and escapes special chars',
        () {
      final html = buildRevenueReportPrintHtml(
        hostName: 'Nguyễn Văn A',
        periodLabel: 'Năm 2026 <script>',
        exportedAt: '27/11/2026 14:50',
        kpis: const [
          (
            label: 'Lợi nhuận ròng',
            value: '52.400.000 ₫',
            note: 'Biên lợi nhuận 76%',
          ),
        ],
        topVillas: const [
          (
            name: 'Studio Biển Palm Oasis',
            revenueText: '16.8 Tr',
            sharePercent: 25
          ),
        ],
      );

      expect(html, contains('<!DOCTYPE html>'));
      expect(html, contains('window.print()'));
      expect(html, contains('Chủ nhà (Host): Nguyễn Văn A'));
      expect(html, contains('Năm 2026 &lt;script&gt;'));
      expect(html, contains('margin: 0;'));
      expect(html, isNot(contains('#059669')));
      expect(html, contains('Studio Biển Palm Oasis'));
      expect(html, contains('52.400.000 ₫'));
    });

    test(
        'buildBookingsXlsxBytes generates a valid OOXML .xlsx archive with headers, rows, and SUM formula',
        () {
      final bytes = buildBookingsXlsxBytes(
        exportedAt: '27/11/2026 15:40',
        filterSummary: 'Tất cả (2)',
        rows: const [
          BookingExcelRow(
            bookingCode: '#PLM-089',
            guestName: 'Lê Hoàng Long',
            guestPhone: '0912345678',
            guestEmail: 'long@example.com',
            listingTitle: 'Palm Riverside Villa & Spa',
            checkInDate: '27/11/2026',
            checkOutDate: '29/11/2026',
            nights: 2,
            guestCount: 8,
            totalAmount: 12500000,
            statusLabel: 'Đã xác nhận',
            note: 'Nhận phòng sớm 12h',
          ),
          BookingExcelRow(
            bookingCode: '#PLM-092',
            guestName: 'Nguyễn Thu Hà',
            guestPhone: '0987654321',
            guestEmail: 'ha@example.com',
            listingTitle: 'The Palm Villa Vũng Tàu',
            checkInDate: '28/11/2026',
            checkOutDate: '30/11/2026',
            nights: 2,
            guestCount: 14,
            totalAmount: 18900000,
            statusLabel: 'Đã thanh toán',
            note: '—',
          ),
        ],
      );

      // ZIP signature PK\x03\x04
      expect(bytes.take(4), equals([0x50, 0x4B, 0x03, 0x04]));

      // Uncompressed STORE entries contain the XML files and Vietnamese text cleanly
      final rawText = utf8.decode(bytes, allowMalformed: true);
      expect(rawText, contains('xl/workbook.xml'));
      expect(rawText, contains('xl/worksheets/sheet1.xml'));
      expect(rawText, contains('xl/styles.xml'));
      expect(rawText, contains('DANH SÁCH ĐƠN ĐẶT PHÒNG - THE PALM VILLA'));
      expect(rawText, contains('Lê Hoàng Long'));
      expect(rawText, contains('Palm Riverside Villa &amp; Spa'));
      expect(rawText, contains('SUM(K5:K6)'));
      expect(rawText, contains('<v>31400000</v>'));
    });

    test(
        'buildRevenueReportXlsxBytes generates a valid OOXML .xlsx archive for revenue report',
        () {
      final bytes = buildRevenueReportXlsxBytes(
        hostName: 'Trần Ngọc Lan',
        periodLabel: 'Năm 2026',
        exportedAt: '27/11/2026 16:35',
        kpis: const [
          (
            label: 'Doanh thu thực nhận',
            value: '68.880.000 ₫',
            note: '+24% so với tháng trước',
          ),
        ],
        topVillas: const [
          (
            name: 'Palm Riverside Villa',
            revenueText: '45.2 Tr',
            sharePercent: 65
          ),
        ],
      );

      expect(bytes.take(4), equals([0x50, 0x4B, 0x03, 0x04]));
      final rawText = utf8.decode(bytes, allowMalformed: true);
      expect(rawText, contains('xl/workbook.xml'));
      expect(rawText, contains('xl/worksheets/sheet1.xml'));
      expect(rawText, contains('BÁO CÁO DOANH THU - THE PALM VILLA'));
      expect(rawText, contains('Trần Ngọc Lan'));
      expect(rawText, contains('Palm Riverside Villa'));
    });
  });
}
