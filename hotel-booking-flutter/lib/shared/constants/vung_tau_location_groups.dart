/// Mô hình cụm khu vực địa lý chuẩn tại thành phố biển Vũng Tàu (ví dụ Bãi Sau, Bãi Trước, Long Cung, Chí Linh).
class VungTauLocationGroup {
  /// Khóa định danh chuẩn dạng `snake_case` (ví dụ `'bai_sau'`).
  final String key;

  /// Mã định danh đường dẫn dạng `kebab-case` (ví dụ `'bai-sau'`).
  final String id;

  /// Tên hiển thị tiếng Việt chuẩn của khu vực (ví dụ `'Bãi Sau'`).
  final String label;

  /// Chuỗi liệt kê các tuyến đường tiêu biểu trực thuộc khu vực.
  final String subtitle;

  /// Khởi tạo thông tin cụm khu vực Vũng Tàu `VungTauLocationGroup`.
  const VungTauLocationGroup({
    required this.key,
    String? id,
    required this.label,
    required this.subtitle,
  }) : id = id ?? key;
}

/// Danh mục 8 cụm khu vực du lịch chuẩn tại thành phố Vũng Tàu phục vụ tìm kiếm và lọc theo khu vực bằng chữ.
///
/// Giải thuật chuẩn hóa định danh khu vực (Canonical Area Group Resolution):
/// - Ánh xạ song ánh không phân biệt chữ hoa/thường giữa 3 dạng khóa:
///   `key` (`bai_sau`), `id` (`bai-sau`) và `label` (`Bãi Sau`).
/// - Đảm bảo tham số `locationGroup` gửi lên Backend luôn khớp danh mục chuẩn của `listings.validator.ts`
///   mà không phụ thuộc vào bất kỳ API bản đồ bên thứ ba nào.
abstract final class VungTauLocationGroups {
  /// Danh sách cố định 8 cụm khu vực nổi bật tại Vũng Tàu khớp hoàn toàn với Backend `vung-tau-location-groups.ts`.
  static const List<VungTauLocationGroup> locationGroups = [
    VungTauLocationGroup(
      key: 'bai_sau',
      id: 'bai-sau',
      label: 'Bãi Sau',
      subtitle:
          'Thùy Vân, Phan Chu Trinh, Phó Đức Chính, Hoàng Hoa Thám, Võ Thị Sáu, La Văn Cầu, Lê Hồng Phong, Đồi Ngọc Tước, Hồ Quý Ly, Lạc Long Quân, Tô Hiến Thành, Á Châu, Bàu Sen',
    ),
    VungTauLocationGroup(
      key: 'bai_truoc',
      id: 'bai-truoc',
      label: 'Bãi Trước',
      subtitle:
          'Trần Phú, Quang Trung, Hạ Long, Lê Quý Đôn, Thủ Khoa Huân, Lý Tự Trọng, Nguyễn Du, Ba Cu',
    ),
    VungTauLocationGroup(
      key: 'long_cung',
      id: 'long-cung',
      label: 'Long Cung',
      subtitle: 'Long Cung, D5, Thùy Dương, Hà Huy Tập',
    ),
    VungTauLocationGroup(
      key: 'chi_linh',
      id: 'chi-linh',
      label: 'Chí Linh',
      subtitle: 'Chí Linh, Bình Minh, Nguyễn Hữu Cảnh, Khu đô thị Chí Linh',
    ),
    VungTauLocationGroup(
      key: 'thuy_tien',
      id: 'thuy-tien',
      label: 'Thủy Tiên',
      subtitle: 'Thủy Tiên, D5, Đường 3/2 ven biển, Khu du lịch Thủy Tiên',
    ),
    VungTauLocationGroup(
      key: 'trung_tam',
      id: 'trung-tam',
      label: 'Trung tâm',
      subtitle:
          'Lê Hồng Phong, Nguyễn Thái Học, Trương Công Định, Nguyễn An Ninh, Ba Cu, Lý Thường Kiệt',
    ),
    VungTauLocationGroup(
      key: 'tran_phu',
      id: 'tran-phu',
      label: 'Trần Phú',
      subtitle: 'Trần Phú, Bãi Dâu',
    ),
    VungTauLocationGroup(
      key: 'thuy_van',
      id: 'thuy-van',
      label: 'Thùy Vân',
      subtitle: 'Thùy Vân',
    ),
  ];

  /// Giải thuật khử dấu tiếng Việt về chữ thường ASCII để đối sánh định danh khu vực bất biến dấu thanh:
  /// Duyệt bảng ánh xạ nguyên âm có dấu và phụ âm `đ`, nén khoảng trắng liên tiếp về một khoảng trắng đơn.
  static String _foldVietnamese(String input) {
    var result = input.toLowerCase().trim();
    const diacritics = <String, String>{
      'a': 'àáạảãâầấậẩẫăằắặẳẵ',
      'e': 'èéẹẻẽêềếệểễ',
      'i': 'ìíịỉĩ',
      'o': 'òóọỏõôồốộổỗơờớợởỡ',
      'u': 'ùúụủũưừứựửữ',
      'y': 'ỳýỵỷỹ',
      'd': 'đ',
    };
    diacritics.forEach((ascii, chars) {
      for (final rune in chars.runes) {
        result = result.replaceAll(String.fromCharCode(rune), ascii);
      }
    });
    return result.replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Tìm [VungTauLocationGroup] tương ứng theo `key` (`bai_sau`), `id` (`bai-sau`), `label` có dấu (`Bãi Sau`) hoặc không dấu (`bai sau`).
  static VungTauLocationGroup? findLocationGroup(String? raw) {
    // Giải thuật dò tuyến tính O(n) (n = 8) trên danh mục cố định sau khi cắt khoảng trắng, hạ chữ thường và khử dấu tiếng Việt:
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim().toLowerCase();
    final folded = _foldVietnamese(raw);
    for (final group in locationGroups) {
      if (group.key.toLowerCase() == trimmed ||
          group.id.toLowerCase() == trimmed ||
          group.label.toLowerCase() == trimmed ||
          _foldVietnamese(group.label) == folded) {
        return group;
      }
    }
    return null;
  }

  /// Quy đổi mọi định danh khu vực (`bai_sau`, `bai-sau`, `Bãi Sau`) về tên chuẩn tiếng Việt cho Backend (`"Bãi Sau"`).
  static String? resolveLocationGroupName(String? raw) {
    final group = findLocationGroup(raw);
    return group?.label;
  }

  /// Quy đổi mọi định danh khu vực về khóa chuẩn `snake_case` (`bai_sau`, ...).
  static String? resolveLocationGroupKey(String? raw) {
    final group = findLocationGroup(raw);
    return group?.key;
  }
}
