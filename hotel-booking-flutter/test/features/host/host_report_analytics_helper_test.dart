import 'package:flutter_test/flutter_test.dart';
import 'package:hotel_booking_flutter/features/host/domain/host_models.dart';
import 'package:hotel_booking_flutter/features/host/presentation/utils/host_report_analytics_helper.dart';

void main() {
  group('host_report_analytics_helper period locking', () {
    final minMonth = DateTime(2026, 10, 1);
    final maxMonth = DateTime(2026, 12, 1);
    final today = DateTime(2026, 12, 1);

    test(
        'isReportMonthDisabled locks months before host join and future months',
        () {
      expect(
          isReportMonthDisabled(2026, 9,
              minMonth: minMonth, maxMonth: maxMonth),
          isTrue);
      expect(
          isReportMonthDisabled(2025, 12,
              minMonth: minMonth, maxMonth: maxMonth),
          isTrue);
      expect(
          isReportMonthDisabled(2026, 10,
              minMonth: minMonth, maxMonth: maxMonth),
          isFalse);
      expect(
          isReportMonthDisabled(2026, 11,
              minMonth: minMonth, maxMonth: maxMonth),
          isFalse);
      expect(
          isReportMonthDisabled(2026, 12,
              minMonth: minMonth, maxMonth: maxMonth),
          isFalse);
      expect(
          isReportMonthDisabled(2027, 1,
              minMonth: minMonth, maxMonth: maxMonth),
          isTrue);
    });

    test(
        'isReportQuarterDisabled locks quarters before host join and future quarters',
        () {
      expect(
          isReportQuarterDisabled(2026, 3,
              minMonth: minMonth, maxMonth: maxMonth),
          isTrue);
      expect(
          isReportQuarterDisabled(2026, 4,
              minMonth: minMonth, maxMonth: maxMonth),
          isFalse);
      expect(
          isReportQuarterDisabled(2027, 1,
              minMonth: minMonth, maxMonth: maxMonth),
          isTrue);
    });

    test('isReportYearDisabled locks years outside host range', () {
      expect(isReportYearDisabled(2025, minMonth: minMonth, maxMonth: maxMonth),
          isTrue);
      expect(isReportYearDisabled(2026, minMonth: minMonth, maxMonth: maxMonth),
          isFalse);
      expect(isReportYearDisabled(2027, minMonth: minMonth, maxMonth: maxMonth),
          isTrue);
    });

    test('isReportWeekDisabled locks weeks before host join and future weeks',
        () {
      // Week ending 2026-09-27 is before minMonth 2026-10-01
      expect(
        isReportWeekDisabled(DateTime(2026, 9, 21),
            minMonth: minMonth, today: today),
        isTrue,
      );
      // Current week 2026-11-30..2026-12-06 starts on 2026-11-30 <= today (2026-12-01)
      expect(
        isReportWeekDisabled(DateTime(2026, 11, 30),
            minMonth: minMonth, today: today),
        isFalse,
      );
      // Future week starting 2026-12-07 > today (2026-12-01)
      expect(
        isReportWeekDisabled(DateTime(2026, 12, 7),
            minMonth: minMonth, today: today),
        isTrue,
      );
    });
  });

  group('computeHostReportPeriodMetrics', () {
    test(
        'calculates ADR, occupancy, net profit, margin and top villas within [fromDay, toDay]',
        () {
      const report = HostRevenueReport(
        grossRevenue: 10000000,
        hostRevenue: 9100000,
        refundedAmount: 100000,
        bookingCount: 2,
      );

      final listings = [
        {'id': '1', 'title': 'Villa Biển'},
        {'id': '2', 'title': 'Villa Đồi'},
      ];

      final bookings = [
        // Inside November 2026, valid
        {
          'listingId': '1',
          'listingTitle': 'Villa Biển',
          'status': 'confirmed',
          'checkInDate': '2026-11-05',
          'checkOutDate': '2026-11-08',
          'nights': 3,
          'hostPayout': 6000000,
        },
        // Inside November 2026, valid
        {
          'listingId': '2',
          'listingTitle': 'Villa Đồi',
          'status': 'paid',
          'checkInDate': '2026-11-10',
          'checkOutDate': '2026-11-12',
          'nights': 2,
          'hostPayout': 3100000,
        },
        // Inside November 2026, but cancelled -> excluded
        {
          'listingId': '1',
          'listingTitle': 'Villa Biển',
          'status': 'cancelled',
          'checkInDate': '2026-11-15',
          'nights': 5,
          'hostPayout': 9000000,
        },
        // Outside November 2026 (October) -> excluded
        {
          'listingId': '2',
          'listingTitle': 'Villa Đồi',
          'status': 'confirmed',
          'checkInDate': '2026-10-20',
          'nights': 4,
          'hostPayout': 8000000,
        },
      ];

      final metrics = computeHostReportPeriodMetrics(
        revenueReport: report,
        bookings: bookings,
        listings: listings,
        fromDay: DateTime(2026, 11, 1),
        toDay: DateTime(2026, 11, 30),
      );

      expect(metrics.totalNights, equals(5));
      expect(metrics.adr, equals(2000000.0)); // 10,000,000 / 5
      // Backend đã trừ hoàn tiền & phí sàn vào hostRevenue, không trừ lặp refundedAmount.
      expect(metrics.netProfit, equals(9100000.0));
      expect(metrics.marginPercent, equals(91)); // 9,100,000 / 10,000,000
      // 5 nights / (2 listings * 30 days) = 8.333...%
      expect(metrics.occupancyPercent, closeTo(8.33, 0.01));
      expect(metrics.topVillas.first.title, equals('Villa Biển'));
      expect(metrics.topVillas.first.amount, equals(6000000.0));
      expect(metrics.topVillas[1].title, equals('Villa Đồi'));
      expect(metrics.topVillas[1].amount, equals(3100000.0));
    });
  });
}
