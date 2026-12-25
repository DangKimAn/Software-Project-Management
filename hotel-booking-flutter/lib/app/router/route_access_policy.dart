import '../../features/auth/domain/entities/user.dart';

/// Cấp độ phân quyền truy cập của từng tuyến đường trong ứng dụng.
///
/// Phân tách rạch ròi sáu miền quyền hạn để mọi lớp kiểm tra (`GoRouter.redirect`,
/// `RouteAuthGuard`, `AuthNotifier.resolvePostAuthRedirectPath`) dùng chung một nguồn chân lý duy nhất.
enum RouteAccessLevel {
  public,
  authenticated,
  nonAdminAuthenticated,
  guestOnboardingOnly,
  hostOnly,
  adminOnly,
}

/// Nguồn chân lý duy nhất (Single Source of Truth) về chính sách phân quyền và điều hướng tuyến đường.
///
/// Giải thuật tập trung hóa chính sách phân quyền RBAC:
/// - Chuẩn hóa đường dẫn đầu vào về dạng chữ thường không chứa query string.
/// - Phân loại tuyến đường theo 7 nhóm miền nghiệp vụ (Auth Entry, Admin Portal, Host Portal,
///   Host Onboarding Register, Host Onboarding Status, Guest-only Booking/Wishlist/Payment, Guest Messages).
/// - Cung cấp hàm phân giải chuyển hướng thống nhất cho cả `GoRouter.redirect` và hậu đăng nhập (`resolvePostAuthRedirectPath`),
///   ngăn chặn triệt để tình trạng Host/Admin lọt vào `/tro-thanh-host/*` hoặc Admin lọt vào tuyến đặt phòng của Khách.
abstract final class RouteAccessPolicy {
  /// Chuẩn hóa đường dẫn URI (loại bỏ query/fragment, bỏ dấu `/` dư ở cuối trừ `'/'`).
  static String normalizePath(String rawPath) {
    final withoutQuery = rawPath.split('?').first.split('#').first.trim();
    if (withoutQuery.isEmpty || withoutQuery == '/') return '/';
    final lower = withoutQuery.toLowerCase();
    return lower.endsWith('/') ? lower.substring(0, lower.length - 1) : lower;
  }

  /// Kiểm tra `path` có thuộc nhóm cổng xác thực (đăng nhập, đăng ký, quên mật khẩu) hay không.
  static bool isAuthEntryPath(String path) {
    final p = normalizePath(path);
    return p == '/dang-nhap' ||
        p == '/login' ||
        p == '/dang-ky' ||
        p == '/register' ||
        p == '/quen-mat-khau' ||
        p == '/forgot-password' ||
        p == '/dat-lai-mat-khau' ||
        p == '/reset-password';
  }

  /// Kiểm tra `path` có thuộc Cổng Quản trị viên (`/admin` hoặc `/admin/*`) hay không.
  static bool isAdminRoutePath(String path) {
    final p = normalizePath(path);
    return p == '/admin' || p.startsWith('/admin/');
  }

  /// Kiểm tra `path` có thuộc Cổng Chủ nhà (`/chu-nha/*` hoặc `/host/*`) hay không.
  static bool isHostPortalRoutePath(String path) {
    final p = normalizePath(path);
    return p == '/chu-nha' ||
        p.startsWith('/chu-nha/') ||
        p == '/host' ||
        p.startsWith('/host/');
  }

  /// Kiểm tra `path` có thuộc màn hình giới thiệu / biểu mẫu đăng ký làm Host hay không.
  static bool isHostOnboardingRegisterPath(String path) {
    final p = normalizePath(path);
    return p == '/tro-thanh-host' || p == '/tro-thanh-host/dang-ky';
  }

  /// Kiểm tra `path` có thuộc màn hình theo dõi trạng thái hồ sơ đăng ký Host hay không.
  static bool isHostOnboardingStatusPath(String path) {
    return normalizePath(path) == '/tro-thanh-host/trang-thai';
  }

  /// Kiểm tra `path` có thuộc bất kỳ màn hình nào trong luồng đăng ký Host (`/tro-thanh-host*`) hay không.
  static bool isHostOnboardingPath(String path) {
    return isHostOnboardingRegisterPath(path) ||
        isHostOnboardingStatusPath(path);
  }

  /// Kiểm tra `path` có phải tuyến tin nhắn của phân hệ Khách (`/messages`, `/tin-nhan`) hay không.
  static bool isGuestMessagesPath(String path) {
    final p = normalizePath(path);
    return p == '/messages' || p == '/tin-nhan';
  }

  /// Kiểm tra `path` có thuộc nhóm tuyến đặt phòng/thanh toán/yêu thích vốn không dành cho Quản trị viên hay không.
  static bool isGuestOnlyBookingPath(String path) {
    final p = normalizePath(path);
    return p == '/favorites' ||
        p == '/yeu-thich' ||
        p == '/trips' ||
        p == '/account/trips' ||
        p == '/gio-cho-dat' ||
        p == '/thanh-toan/ket-qua' ||
        p.startsWith('/thanh-toan/') ||
        (p.startsWith('/villa/') && p.endsWith('/nhan-tin-host'));
  }

  /// Kiểm tra tuyến đường có yêu cầu người dùng đã xác thực mới được truy cập hay không.
  static bool isProtectedRoutePath(String path) {
    final p = normalizePath(path);
    if (isAdminRoutePath(p) || isHostPortalRoutePath(p)) {
      return true;
    }
    return isGuestOnlyBookingPath(p) ||
        isGuestMessagesPath(p) ||
        p == '/settings' ||
        p == '/account/profile' ||
        p == '/tro-thanh-host/dang-ky' ||
        p == '/tro-thanh-host/trang-thai';
  }

  /// Xác định các tuyến thuộc Shell / Tab cấp cao phải điều hướng bằng `go()` thay vì `push()`
  /// để bảo toàn vòng đời vỏ giao diện và loại trừ triệt để lỗi trùng `Page.key`.
  static bool shouldUseGoInsteadOfPush(String route) {
    final p = normalizePath(route);
    if (isHostPortalRoutePath(p) && p != '/chu-nha/cho-nghi/them-moi') {
      return true;
    }
    if (isAdminRoutePath(p)) {
      return true;
    }
    return p == '/' ||
        p == '/messages' ||
        p == '/tin-nhan' ||
        p == '/trips' ||
        p == '/account/trips' ||
        p == '/settings' ||
        p == '/account/profile';
  }

  /// Trả về tuyến mặc định phù hợp với vai trò của `user`.
  static String defaultRouteForUser(User user) {
    if (user.isAdmin) return '/admin';
    if (user.isHost) return '/chu-nha/cho-nghi';
    if (user.isNewHost) return '/tro-thanh-host/trang-thai';
    return '/account/profile';
  }

  /// Kiểm tra `user` có được phép dựng màn hình ở mức truy cập `accessLevel` hay không.
  static bool isAuthorized(RouteAccessLevel accessLevel, User? user) {
    if (accessLevel == RouteAccessLevel.public) return true;
    if (user == null) return false;
    switch (accessLevel) {
      case RouteAccessLevel.public:
        return true;
      case RouteAccessLevel.authenticated:
        return true;
      case RouteAccessLevel.nonAdminAuthenticated:
        return !user.isAdmin;
      case RouteAccessLevel.guestOnboardingOnly:
        return !user.isHost && !user.isAdmin;
      case RouteAccessLevel.hostOnly:
        return user.isHost && !user.isAdmin;
      case RouteAccessLevel.adminOnly:
        return user.isAdmin;
    }
  }

  /// Giải thuật kiểm định và trả về đường dẫn chuyển hướng bắt buộc cho người dùng đã xác thực `user`
  /// khi truy cập `uri` (trả về `null` nếu tuyến đường hợp lệ với vai trò hiện tại).
  static String? resolveRestrictedRouteRedirect(User user, Uri uri) {
    final p = normalizePath(uri.path);

    if (isAdminRoutePath(p) && !user.isAdmin) {
      return defaultRouteForUser(user);
    }

    if (isHostPortalRoutePath(p) && (!user.isHost || user.isAdmin)) {
      return defaultRouteForUser(user);
    }

    // Chặn Host đã được duyệt và Admin truy cập lại toàn bộ luồng đăng ký Host (`/tro-thanh-host*`).
    if (isHostOnboardingPath(p) && (user.isHost || user.isAdmin)) {
      return defaultRouteForUser(user);
    }

    // Định tuyến tin nhắn của Admin sang Hộp thư Quản trị (`/admin/tin-nhan`) kèm bảo toàn `conversationId`.
    if (user.isAdmin && isGuestMessagesPath(p)) {
      final convId = uri.queryParameters['conversationId']?.trim();
      if (convId != null && convId.isNotEmpty) {
        return Uri(
          path: '/admin/tin-nhan',
          queryParameters: <String, String>{'conversationId': convId},
        ).toString();
      }
      return '/admin/tin-nhan';
    }

    // Chặn Admin truy cập các luồng đặt phòng / thanh toán / yêu thích vốn chỉ dành cho khách lưu trú.
    if (user.isAdmin && isGuestOnlyBookingPath(p)) {
      return '/admin';
    }

    return null;
  }

  /// Giải thuật tạo khóa lưu phân khu cuối cùng của Host cô lập theo `userId`, tránh rò rỉ chéo tài khoản.
  static String scopedHostSectionPrefsKey(String? userId) {
    final trimmed = userId?.trim() ?? '';
    if (trimmed.isEmpty) return 'host_last_active_section_slug';
    return 'host_last_active_section_slug_$trimmed';
  }
}
