import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/date/booking_date.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/animations/source_animations.dart';

/// Nút bọc từng ô ngày trên lịch với hiệu ứng nảy đàn hồi nhẹ, tự động tắt chuyển động khi hệ điều hành bật giảm hiệu ứng.
///
/// `@keyframes datePop` interactive day cell wrapper respecting reduced motion.
class DatePopButton extends StatefulWidget {
  /// Cho biết ô ngày hiện tại có đang là mốc đầu hoặc mốc cuối của khoảng chọn hay không.
  final bool isSelected;

  /// Hàm gọi lại khi người dùng chạm vào ô ngày hợp lệ.
  final VoidCallback? onTap;

  /// Widget nội dung hiển thị bên trong ô ngày.
  final Widget child;

  /// Khởi tạo nút ô ngày `DatePopButton`.
  const DatePopButton({
    super.key,
    required this.isSelected,
    this.onTap,
    required this.child,
  });

  @override
  State<DatePopButton> createState() => _DatePopButtonState();
}

class _DatePopButtonState extends State<DatePopButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final targetScale = _isPressed ? 0.92 : (widget.isSelected ? 1.08 : 1.0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap != null
          ? (_) => setState(() => _isPressed = true)
          : null,
      onTapUp: widget.onTap != null
          ? (_) => setState(() => _isPressed = false)
          : null,
      onTapCancel: widget.onTap != null
          ? () => setState(() => _isPressed = false)
          : null,
      onTap: widget.onTap,
      child: disableAnimations
          ? widget.child
          : AnimatedScale(
              scale: targetScale,
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutBack,
              child: widget.child,
            ),
    );
  }
}

/// Bộ chọn khoảng ngày nhận - trả phòng tương tác trực tiếp với lịch kín phòng theo quy ước nửa mở `[checkIn, checkOut)`.
///
/// Ngăn người dùng chọn ngày quá khứ (theo múi giờ Việt Nam `UTC+7`) hoặc chọn khoảng ngày cắt ngang qua đêm đã có khách đặt,
/// đồng thời hỗ trợ nghiệp vụ trả phòng vào đúng buổi sáng ngày khách kế tiếp nhận phòng.
class BookingDateRangePicker extends StatefulWidget {
  /// Ngày nhận phòng khởi tạo ban đầu (nếu có).
  final BookingDate? initialCheckIn;

  /// Ngày trả phòng khởi tạo ban đầu (nếu có).
  final BookingDate? initialCheckOut;

  /// Tập hợp các đêm đã kín phòng truyền dưới dạng đối tượng `BookingDate`.
  final Set<BookingDate> bookedDates;

  /// Tập hợp các đêm đã kín phòng truyền dưới dạng chuỗi chuẩn ISO (`YYYY-MM-DD`).
  final Set<String> bookedDatesIso;

  /// Ngày tối thiểu được phép bắt đầu chọn (mặc định là hôm nay theo giờ Việt Nam).
  final BookingDate? minDate;

  /// Cho phép mở rộng hiển thị 2 tháng liên tiếp cạnh nhau khi không gian ngang >= 680px.
  final bool enableDualMonth;

  /// Hàm gọi lại trả về cặp `(checkIn, checkOut)` mỗi khi người dùng thay đổi lựa chọn.
  final ValueChanged<(BookingDate?, BookingDate?)> onRangeSelected;

  /// Khởi tạo bộ chọn khoảng ngày lưu trú `BookingDateRangePicker`.
  const BookingDateRangePicker({
    super.key,
    this.initialCheckIn,
    this.initialCheckOut,
    this.bookedDates = const {},
    this.bookedDatesIso = const {},
    this.minDate,
    this.enableDualMonth = false,
    required this.onRangeSelected,
  });

  @override
  State<BookingDateRangePicker> createState() => _BookingDateRangePickerState();
}

class _BookingDateRangePickerState extends State<BookingDateRangePicker> {
  static const Color _rangeHighlightColor = AppColors.rangeBackground;

  late DateTime _currentMonth;
  BookingDate? _checkIn;
  BookingDate? _checkOut;
  String? _errorMessage;

  // Giải thuật chuẩn hóa mốc ngày tối thiểu khả dụng theo múi giờ Việt Nam (Asia/Ho_Chi_Minh, UTC+7):
  // Luôn khóa các ngày quá khứ theo BookingDate.todayVn() thay vì giờ hệ thống thiết bị để tránh lệch ngày khi thiết bị khác múi giờ.
  BookingDate get _effectiveMinDate => widget.minDate ?? BookingDate.todayVn();

  Set<BookingDate> get _effectiveBookedDates {
    if (widget.bookedDatesIso.isEmpty) return widget.bookedDates;
    return {
      ...widget.bookedDates,
      for (final iso in widget.bookedDatesIso)
        if (BookingDate.tryParseIso(iso) != null) BookingDate.tryParseIso(iso)!,
    };
  }

  /// Tìm đêm đã kín phòng sớm nhất nằm sau `_checkIn` khi người dùng đang trong bước chọn ngày trả phòng.
  ///
  /// Theo quy ước khoảng nửa mở `[checkIn, checkOut)`, đúng ngày `earliest` này VẪN ĐƯỢC PHÉP chọn làm
  /// ngày trả phòng (khách trả phòng trước 12:00 trưa, đoàn kế tiếp nhận phòng từ 14:00 chiều),
  /// nhưng mọi ngày nằm sau `earliest` đều bị khóa để không cắt ngang đêm đã đặt.
  ///
  /// Finds the earliest booked night strictly after [_checkIn] when selecting check-out.
  /// Per half-open interval `[checkIn, checkOut)`, this earliest booked date IS allowed
  /// as a check-out date, while dates strictly after it are blocked.
  BookingDate? get _firstBookedAfterCheckIn {
    if (_checkIn == null || _checkOut != null) return null;
    BookingDate? earliest;
    for (final b in _effectiveBookedDates) {
      if (b.isAfter(_checkIn!)) {
        if (earliest == null || b.isBefore(earliest)) {
          earliest = b;
        }
      }
    }
    return earliest;
  }

  @override
  void initState() {
    super.initState();
    _checkIn = widget.initialCheckIn;
    _checkOut = widget.initialCheckOut;
    final seed = _checkIn ?? widget.minDate ?? BookingDate.todayVn();
    _currentMonth = DateTime(seed.year, seed.month);
  }

  @override
  void didUpdateWidget(covariant BookingDateRangePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCheckIn != oldWidget.initialCheckIn ||
        widget.initialCheckOut != oldWidget.initialCheckOut) {
      _checkIn = widget.initialCheckIn;
      _checkOut = widget.initialCheckOut;
      // Dịch chuyển tháng hiển thị khi ngày nhận phòng mới từ bên ngoài rơi vào tháng khác.
      if (widget.initialCheckIn != oldWidget.initialCheckIn &&
          _checkIn != null) {
        _currentMonth = DateTime(_checkIn!.year, _checkIn!.month);
      }
    }
  }

  /// Kiểm tra xem ngày `day` có hợp lệ để làm mốc trả phòng `checkOut` cho `_checkIn` hiện tại hay không.
  bool _canUseDayAsCheckOut(BookingDate day) {
    if (_checkIn == null || _checkOut != null) return false;
    if (!day.isAfter(_checkIn!)) return false;
    return BookingDate.isRangeAvailable(
      checkIn: _checkIn!,
      checkOut: day,
      bookedNights: _effectiveBookedDates,
    );
  }

  /// Xử lý máy trạng thái chọn ngày nhận / trả phòng và kiểm tra ràng buộc không vắt qua đêm đã kín.
  ///
  /// Giải thuật xử lý chọn ngày theo khoảng nửa mở `[checkIn, checkOut)`:
  /// 1. **Chặn ngày quá khứ**: Bỏ qua thao tác nếu `day < _effectiveMinDate` (`BookingDate.todayVn()`).
  /// 2. **Xử lý khi chạm vào ngày có trong `booked` (đêm đã kín)**:
  ///    - Ngoại lệ biên trả phòng nửa mở `[checkIn, checkOut)`: Nếu đã có `_checkIn`, chưa có `_checkOut`,
  ///      `day > _checkIn` và toàn bộ các đêm trong `[_checkIn, day)` đều trống (`_canUseDayAsCheckOut(day)`),
  ///      cho phép chốt `_checkOut = day` (trả phòng buổi sáng cùng ngày khách sau nhận phòng buổi chiều).
  ///    - Mọi trường hợp còn lại (chọn làm `checkIn` hoặc vắt qua đêm đã đặt trước đó) đều báo lỗi `'Ngày này đã kín'`.
  /// 3. **Xử lý khi chạm vào ngày trống**:
  ///    - Nếu chưa có `_checkIn` hoặc đã chọn đủ cặp `(_checkIn, _checkOut)`: khởi tạo lượt chọn mới `_checkIn = day, _checkOut = null`.
  ///    - Nếu đang chờ chọn `_checkOut` mà chạm vào ngày `<= _checkIn`: dời mốc bắt đầu `_checkIn = day`.
  ///    - Nếu chạm vào ngày `> _checkIn`: đối soát `BookingDate.isRangeAvailable` trên đoạn nửa mở `[_checkIn, day)`;
  ///      nếu có bất kỳ đêm kín nào xen giữa thì chặn lại và báo `'Ngày này đã kín'`, ngược lại hoàn tất cặp ngày.
  void _onDayTapped(BookingDate day) {
    if (day.isBefore(_effectiveMinDate)) {
      return;
    }

    final booked = _effectiveBookedDates;
    final isBookedNight = booked.contains(day);
    final isSelectingCheckOut =
        _checkIn != null && _checkOut == null && day.isAfter(_checkIn!);

    if (isBookedNight) {
      // Half-open [checkIn, checkOut): allow selecting the first booked date after checkIn as checkOut!
      if (isSelectingCheckOut && _canUseDayAsCheckOut(day)) {
        setState(() {
          _errorMessage = null;
          _checkOut = day;
          widget.onRangeSelected((_checkIn, _checkOut));
        });
        return;
      }
      setState(() => _errorMessage = context.l10n.dateBooked);
      return;
    }

    setState(() {
      _errorMessage = null;

      // If no check-in selected yet, or both already selected, start new selection
      if (_checkIn == null || (_checkIn != null && _checkOut != null)) {
        _checkIn = day;
        _checkOut = null;
        widget.onRangeSelected((_checkIn, null));
      } else {
        // We have check-in, selecting check-out
        if (day.isBefore(_checkIn!) || day.isAtSameMomentAs(_checkIn!)) {
          // Tapped before or same day -> reset check-in to this day
          _checkIn = day;
          _checkOut = null;
          widget.onRangeSelected((_checkIn, null));
        } else {
          // Check if range traverses any booked nights
          final isAvailable = BookingDate.isRangeAvailable(
            checkIn: _checkIn!,
            checkOut: day,
            bookedNights: booked,
          );

          if (!isAvailable) {
            _errorMessage = context.l10n.dateBooked;
          } else {
            _checkOut = day;
            widget.onRangeSelected((_checkIn, _checkOut));
          }
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final firstBookedAfter = _firstBookedAfterCheckIn;
    final nextMonth = DateTime(_currentMonth.year, _currentMonth.month + 1);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return CalFadeIn(
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Giải thuật bố cục lịch thích ứng 1 hoặc 2 tháng song song (Responsive Dual-Month Calendar):
          // Khi màn hình bật chế độ hai tháng (`enableDualMonth`) trên khung nhìn rộng (>= 680px và hệ số phóng chữ <= 1.2x),
          // hiển thị 2 tháng liên tiếp cạnh nhau giúp khách chọn nhanh kỳ nghỉ vắt tháng; mặc định giữ 1 tháng chuẩn.
          final showTwoMonths = widget.enableDualMonth &&
              constraints.maxWidth >= 680 &&
              textScale <= 1.2;
          final firstMonthTitle = LocaleFormatters.formatMonthYear(
            _currentMonth.year,
            _currentMonth.month,
            localeCode: context.activeLanguageCode,
            includeComma: false,
          );
          final secondMonthTitle = LocaleFormatters.formatMonthYear(
            nextMonth.year,
            nextMonth.month,
            localeCode: context.activeLanguageCode,
            includeComma: false,
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Month Navigation Header (LucideIcons, 48x48 touch target, neutral color)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Semantics(
                    button: true,
                    label: context.l10n.calendarPrevMonth,
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          _currentMonth = DateTime(
                            _currentMonth.year,
                            _currentMonth.month - 1,
                          );
                        });
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: const SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Icon(
                            LucideIcons.chevronLeft,
                            size: 20,
                            color: AppColors.iconStrong,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (showTwoMonths) ...[
                    Expanded(
                      child: Text(
                        firstMonthTitle.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppTypography.cardTitle.copyWith(fontSize: 15),
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: Text(
                        secondMonthTitle.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppTypography.cardTitle.copyWith(fontSize: 15),
                      ),
                    ),
                  ] else
                    Flexible(
                      child: Text(
                        firstMonthTitle.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.cardTitle.copyWith(fontSize: 15),
                      ),
                    ),
                  Semantics(
                    button: true,
                    label: context.l10n.calendarNextMonth,
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          _currentMonth = DateTime(
                            _currentMonth.year,
                            _currentMonth.month + 1,
                          );
                        });
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: const SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Icon(
                            LucideIcons.chevronRight,
                            size: 20,
                            color: AppColors.iconStrong,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              MonthInSwitcher(
                monthKey: '${_currentMonth.year}-${_currentMonth.month}',
                child: showTwoMonths
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _buildSingleMonthColumn(
                              context,
                              _currentMonth,
                              firstBookedAfter,
                            ),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            child: _buildSingleMonthColumn(
                              context,
                              nextMonth,
                              firstBookedAfter,
                            ),
                          ),
                        ],
                      )
                    : _buildSingleMonthColumn(
                        context,
                        _currentMonth,
                        firstBookedAfter,
                      ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  child: Text(
                    _errorMessage!,
                    style: AppTypography.caption.copyWith(
                      color: AppColors.errorRed,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  /// Dựng một cột lưới tháng dương lịch hoàn chỉnh gồm hàng tiêu đề thứ `T2..CN` và ma trận ô ngày.
  Widget _buildSingleMonthColumn(
    BuildContext context,
    DateTime monthDate,
    BookingDate? firstBookedAfter,
  ) {
    // Giải thuật tính số ngày trong tháng và độ lệch thứ đầu tháng (Thứ Hai = cột 0 .. Chủ Nhật = cột 6):
    // Dùng DateTime(year, month + 1, 0).day để lấy ngày cuối cùng của tháng hiện tại (xử lý chính xác năm nhuận),
    // chèn (firstWeekday - 1) ô rỗng đầu lưới để căn thẳng hàng từng ngày với nhãn thứ T2..CN.
    final daysInMonth = DateTime(monthDate.year, monthDate.month + 1, 0).day;
    final firstWeekday = DateTime(monthDate.year, monthDate.month, 1).weekday;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: LocaleFormatters.weekdayHeaders(
            localeCode: context.activeLanguageCode,
          ).map((w) {
            return Expanded(
              child: Text(
                w,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppTypography.caption.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMuted,
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: (firstWeekday - 1) + daysInMonth,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 4,
            crossAxisSpacing: 0,
          ),
          itemBuilder: (context, index) {
            if (index < firstWeekday - 1) {
              return const SizedBox.shrink();
            }

            final dayNumber = index - (firstWeekday - 1) + 1;
            final date = BookingDate(
              year: monthDate.year,
              month: monthDate.month,
              day: dayNumber,
            );

            final isPast = date.isBefore(_effectiveMinDate);
            final isBooked = _effectiveBookedDates.contains(date);
            final isAllowedCheckOutBoundary = firstBookedAfter != null &&
                date.isAtSameMomentAs(firstBookedAfter);
            final isAfterFirstBooked =
                firstBookedAfter != null && date.isAfter(firstBookedAfter);
            final isCheckIn =
                _checkIn != null && date.isAtSameMomentAs(_checkIn!);
            final isCheckOut =
                _checkOut != null && date.isAtSameMomentAs(_checkOut!);
            final isInRange = _checkIn != null &&
                _checkOut != null &&
                date.isAfter(_checkIn!) &&
                date.isBefore(_checkOut!);

            return _buildCalendarDayCell(
              date: date,
              dayNumber: dayNumber,
              isPast: isPast,
              isBooked: isBooked && !isAllowedCheckOutBoundary,
              isBlockedAfterBooked: isAfterFirstBooked,
              isAllowedCheckOutBoundary: isAllowedCheckOutBoundary,
              isCheckIn: isCheckIn,
              isCheckOut: isCheckOut,
              isInRange: isInRange,
            );
          },
        ),
      ],
    );
  }

  Widget _buildCalendarDayCell({
    required BookingDate date,
    required int dayNumber,
    required bool isPast,
    required bool isBooked,
    required bool isBlockedAfterBooked,
    required bool isAllowedCheckOutBoundary,
    required bool isCheckIn,
    required bool isCheckOut,
    required bool isInRange,
  }) {
    Color? cellBg;
    Color textColor = AppColors.textStrong;
    TextDecoration? textDecoration;

    // Giải thuật ưu tiên hiển thị trạng thái bất khả dụng trước màu chọn Coral:
    // Nếu một ô rơi vào ngày quá khứ hoặc đêm đã kín phòng (không phải biên trả phòng hợp lệ),
    // luôn hiển thị màu mờ / gạch ngang thay vì tô nền Coral đánh lừa người dùng rằng ngày vẫn còn trống.
    if (isPast) {
      textColor = AppColors.textTertiary;
    } else if (isBooked || isBlockedAfterBooked) {
      textColor = AppColors.textTertiary;
      textDecoration = TextDecoration.lineThrough;
    } else if (isCheckIn || isCheckOut) {
      cellBg = AppColors.primary;
      textColor = Colors.white;
    } else if (isInRange) {
      cellBg = _rangeHighlightColor;
      textColor = AppColors.primary;
    }

    final isSelectedEnd = isCheckIn || isCheckOut;

    return Semantics(
      label: isBooked
          ? context.l10n.calendarDayBooked(dayNumber)
          : (isAllowedCheckOutBoundary
              ? context.l10n.calendarDayCheckOutOnly(dayNumber)
              : context.l10n.calendarDay(dayNumber)),
      button: !isPast,
      child: DatePopButton(
        isSelected: isSelectedEnd,
        onTap: isPast ? null : () => _onDayTapped(date),
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: cellBg,
              shape: BoxShape.circle,
              border: isAllowedCheckOutBoundary && !isSelectedEnd
                  ? Border.all(
                      color: AppColors.primary.withValues(alpha: 0.45),
                      width: 1,
                    )
                  : null,
            ),
            // Giải thuật co chữ thích ứng trong ô lịch tròn 36x36 (`FittedBox`):
            // Bọc số ngày 2 chữ số (`10`–`31`) trong `Padding` + `FittedBox(fit: BoxFit.scaleDown)`
            // để không bao giờ bị ngắt thành 2 dòng ở mức phóng chữ `1.8x–2.0x`.
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$dayNumber',
                    maxLines: 1,
                    style: AppTypography.bodyMedium.copyWith(
                      color: textColor,
                      fontWeight: (isSelectedEnd || isInRange)
                          ? FontWeight.w700
                          : FontWeight.w500,
                      decoration: textDecoration,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
