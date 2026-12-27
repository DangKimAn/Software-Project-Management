import '../../domain/host_models.dart';

/// Returns true when [year]-[month] is before [minMonth] (host join month)
/// or after [maxMonth] (current month).
bool isReportMonthDisabled(
  int year,
  int month, {
  required DateTime minMonth,
  required DateTime maxMonth,
}) {
  final target = DateTime(year, month, 1);
  final minM = DateTime(minMonth.year, minMonth.month, 1);
  final maxM = DateTime(maxMonth.year, maxMonth.month, 1);
  return target.isBefore(minM) || target.isAfter(maxM);
}

/// Returns true when [quarter] (1..4) of [year] has no overlap with [minMonth]..[maxMonth].
bool isReportQuarterDisabled(
  int year,
  int quarter, {
  required DateTime minMonth,
  required DateTime maxMonth,
}) {
  final qStart = DateTime(year, (quarter - 1) * 3 + 1, 1);
  final qEnd = DateTime(year, quarter * 3, 1);
  final minM = DateTime(minMonth.year, minMonth.month, 1);
  final maxM = DateTime(maxMonth.year, maxMonth.month, 1);
  return qEnd.isBefore(minM) || qStart.isAfter(maxM);
}

/// Returns true when [year] is outside [minMonth.year]..[maxMonth.year].
bool isReportYearDisabled(
  int year, {
  required DateTime minMonth,
  required DateTime maxMonth,
}) {
  return year < minMonth.year || year > maxMonth.year;
}

/// Returns true when a Monday-to-Sunday week starting at [weekStart]
/// ends before [minMonth] or starts after [today].
bool isReportWeekDisabled(
  DateTime weekStart, {
  required DateTime minMonth,
  required DateTime today,
}) {
  final startDay = DateTime(weekStart.year, weekStart.month, weekStart.day);
  final weekEnd = startDay.add(const Duration(days: 6));
  final minM = DateTime(minMonth.year, minMonth.month, 1);
  final todayDay = DateTime(today.year, today.month, today.day);
  return weekEnd.isBefore(minM) || startDay.isAfter(todayDay);
}

/// Pure metrics snapshot computed for a selected report period `[fromDay, toDay]`.
class HostReportPeriodMetrics {
  final double hostRevenue;
  final double grossRevenue;
  final double netProfit;
  final int marginPercent;
  final double occupancyPercent;
  final double adr;
  final int totalNights;
  final int validBookingsCount;
  final int listingCount;
  final List<({String title, double amount, int sharePercent, double progress})>
      topVillas;

  const HostReportPeriodMetrics({
    required this.hostRevenue,
    required this.grossRevenue,
    required this.netProfit,
    required this.marginPercent,
    required this.occupancyPercent,
    required this.adr,
    required this.totalNights,
    required this.validBookingsCount,
    required this.listingCount,
    required this.topVillas,
  });
}

/// Chuyển đổi an toàn mọi giá trị tiền tệ/số từ JSON (`num`, `String`, `null`) sang `double` không ném `TypeError`.
double parseHostAmount(dynamic value) {
  if (value is num) return value.toDouble();
  if (value == null) return 0.0;
  final raw = value.toString().trim();
  if (raw.isEmpty) return 0.0;
  return double.tryParse(raw) ?? 0.0;
}

/// Giải thuật tính toán chỉ số KPI theo kỳ báo cáo (`ADR`, tỷ lệ lấp đầy, lợi nhuận ròng, biên lợi nhuận và Top biệt thự):
/// 1. Lọc đơn hợp lệ bằng chuẩn `isSuccessfulHostBooking` trong phạm vi `[fromDay, toDay]` và đúng `listingId` (nếu có).
/// 2. Không trừ lại `refundedAmount` từ `hostRevenue` vì Backend `reports.service.ts` đã tính `netHostShare` sau hoàn tiền và phí sàn.
/// 3. Tính tỷ trọng doanh thu `sharePercent` trên tổng doanh thu toàn bộ các căn thay vì chỉ tổng Top 4.
HostReportPeriodMetrics computeHostReportPeriodMetrics({
  required HostRevenueReport revenueReport,
  required List<Map<String, dynamic>> bookings,
  required List<Map<String, dynamic>> listings,
  required DateTime fromDay,
  required DateTime toDay,
  String? listingId,
}) {
  final scopedListingId = (listingId == null ||
          listingId.trim().isEmpty ||
          listingId.trim() == 'all')
      ? null
      : listingId.trim();
  final fromNormalized = DateTime(fromDay.year, fromDay.month, fromDay.day);
  final toNormalized = DateTime(toDay.year, toDay.month, toDay.day);

  final scopedListings = scopedListingId == null
      ? listings
      : listings.where((l) {
          final id = '${l['listingId'] ?? l['id'] ?? ''}'.trim();
          return id == scopedListingId;
        }).toList();

  final validBookings = bookings.where((b) {
    if (!isSuccessfulHostBooking(b)) return false;

    if (scopedListingId != null) {
      final bListingId =
          '${b['listingId'] ?? b['listing_id'] ?? b['propertyId'] ?? ''}'
              .trim();
      if (bListingId != scopedListingId) return false;
    }

    final rawDate =
        (b['checkInDate'] ?? b['checkIn'] ?? b['createdAt'] ?? '').toString();
    final parsed = DateTime.tryParse(rawDate)?.toLocal();
    if (parsed == null) return false;
    final day = DateTime(parsed.year, parsed.month, parsed.day);
    return !day.isBefore(fromNormalized) && !day.isAfter(toNormalized);
  }).toList();

  var totalNights = 0;
  var bookingsTotalAmount = 0.0;
  final revenueByListing = <String, ({String title, double amount})>{};

  for (final l in scopedListings) {
    final id = '${l['listingId'] ?? l['id'] ?? ''}'.trim();
    final title = (l['title'] ?? 'Biệt thự #$id').toString().trim();
    if (id.isNotEmpty) {
      revenueByListing[id] = (title: title, amount: 0.0);
    }
  }

  for (final b in validBookings) {
    var nights = parseHostAmount(b['nights'] ?? b['totalNights']).round();
    if (nights <= 0) {
      final ci = DateTime.tryParse('${b['checkInDate'] ?? b['checkIn'] ?? ''}');
      final co =
          DateTime.tryParse('${b['checkOutDate'] ?? b['checkOut'] ?? ''}');
      if (ci != null && co != null && co.isAfter(ci)) {
        nights = co.difference(ci).inDays;
      }
    }
    if (nights <= 0) nights = 1;
    totalNights += nights;

    final amount = parseHostAmount(
      b['hostPayout'] ??
          b['hostRevenue'] ??
          b['totalAmount'] ??
          b['totalPrice'],
    );
    bookingsTotalAmount += amount;

    final lId =
        '${b['listingId'] ?? b['listing_id'] ?? b['propertyId'] ?? ''}'.trim();
    final lTitle = (b['listingTitle'] ?? b['propertyTitle'] ?? 'Biệt thự #$lId')
        .toString()
        .trim();
    final key = lId.isNotEmpty ? lId : lTitle;
    if (key.isNotEmpty) {
      final prev = revenueByListing[key];
      revenueByListing[key] = (
        title: prev?.title.isNotEmpty == true ? prev!.title : lTitle,
        amount: (prev?.amount ?? 0.0) + amount,
      );
    }
  }

  final hostRev = revenueReport.hostRevenue > 0
      ? revenueReport.hostRevenue
      : bookingsTotalAmount;
  final grossRev = revenueReport.grossRevenue > 0
      ? revenueReport.grossRevenue
      : bookingsTotalAmount;
  // Backend đã trừ hoàn tiền và phí nền tảng vào `hostRevenue`, không trừ lặp `refundedAmount`.
  final netProfit = hostRev.clamp(0.0, double.infinity);
  final marginPercent =
      grossRev > 0 ? ((netProfit / grossRev) * 100).round() : 0;

  final listingCount = scopedListings.isNotEmpty
      ? scopedListings.length
      : (revenueByListing.isNotEmpty ? revenueByListing.length : 1);
  final periodDays =
      (toNormalized.difference(fromNormalized).inDays + 1).clamp(1, 366);
  final occupancyPercent =
      ((totalNights / (listingCount * periodDays)) * 100).clamp(0.0, 100.0);
  final adr = totalNights > 0 ? (grossRev / totalNights) : 0.0;

  final sortedVillas = revenueByListing.values.toList()
    ..sort((a, b) => b.amount.compareTo(a.amount));
  final totalAllListingsRev =
      sortedVillas.fold<double>(0.0, (sum, item) => sum + item.amount);
  final topSlice = sortedVillas.take(4).toList();

  final topVillas = topSlice.map((item) {
    final sharePercent = totalAllListingsRev > 0
        ? ((item.amount / totalAllListingsRev) * 100).round()
        : 0;
    final progress = totalAllListingsRev > 0
        ? (item.amount / totalAllListingsRev).clamp(0.0, 1.0)
        : 0.0;
    return (
      title: item.title,
      amount: item.amount,
      sharePercent: sharePercent,
      progress: progress,
    );
  }).toList();

  return HostReportPeriodMetrics(
    hostRevenue: hostRev,
    grossRevenue: grossRev,
    netProfit: netProfit,
    marginPercent: marginPercent,
    occupancyPercent: occupancyPercent,
    adr: adr,
    totalNights: totalNights,
    validBookingsCount: revenueReport.bookingCount > 0
        ? revenueReport.bookingCount
        : validBookings.length,
    listingCount: listingCount,
    topVillas: topVillas,
  );
}
