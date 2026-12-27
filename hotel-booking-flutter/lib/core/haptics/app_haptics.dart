import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Dịch vụ phản hồi xúc giác (Haptics) chuẩn Apple HIG có tiết lưu chống spam rung trên toàn ứng dụng.
///
/// Giải thuật tiết lưu xúc giác an toàn đa nền tảng (`Throttled Semantic Haptics`):
/// 1. Tự động bỏ qua trên Flutter Web (`kIsWeb`) vì trình duyệt không hỗ trợ Taptic Engine / HapticFeedback bản địa.
/// 2. Kiểm soát khoảng cách tối thiểu `40ms` giữa hai xung rung liên tiếp (`_minIntervalMs`) nhằm tránh hiện tượng
///    rung chồng gây khó chịu khi người dùng cuộn nhanh hoặc chạm liên tục.
/// 3. Phân tách 4 mức ngữ nghĩa chuẩn Apple: `selection` (tab/chip/ngày lịch), `light` (nút/thẻ/thả tim),
///    `medium` (xác nhận đặt phòng/thanh toán/duyệt) và `heavy` (cảnh báo phá hủy/lỗi nghiêm trọng).
abstract final class AppHaptics {
  static const int _minIntervalMs = 40;
  static int _lastFiredEpochMs = 0;

  static bool _canFire() {
    if (kIsWeb) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastFiredEpochMs < _minIntervalMs) {
      return false;
    }
    _lastFiredEpochMs = now;
    return true;
  }

  /// Phản hồi xúc giác cực nhẹ cho chọn tab, chip lọc, chọn ngày lịch hoặc công tắc.
  static void selection() {
    if (!_canFire()) return;
    HapticFeedback.selectionClick();
  }

  /// Phản hồi xúc giác nhẹ sắc nét cho nút bấm chính, thả tim yêu thích hoặc mở thẻ biệt thự.
  static void light() {
    if (!_canFire()) return;
    HapticFeedback.lightImpact();
  }

  /// Phản hồi xúc giác vừa cho hành động quan trọng (tạo đơn đặt phòng, gửi thanh toán, phê duyệt).
  static void medium() {
    if (!_canFire()) return;
    HapticFeedback.mediumImpact();
  }

  /// Phản hồi xúc giác mạnh cho cảnh báo thao tác phá hủy hoặc thông báo lỗi quan trọng.
  static void heavy() {
    if (!_canFire()) return;
    HapticFeedback.heavyImpact();
  }
}
