import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import '../constants/app_constants.dart';

/// Lớp bộ nhớ đệm ghi xuyên thấu trên RAM (Write-Through In-Memory Token Cache) gắn theo vòng đời phiên `ProviderScope`.
///
/// Giải thuật loại bỏ độ trễ IPC Keystore/Keychain ở mọi yêu cầu HTTP:
/// - Phân biệt rõ trạng thái "chưa đọc lần nào" (`*Loaded == false`) với trạng thái "đã đọc và rỗng" (`null`),
///   nhờ đó cả khách vãng lai lẫn người dùng đã đăng nhập chỉ gọi MethodChannel giải mã đúng 1 lần duy nhất mỗi phiên.
/// - Mọi thao tác ghi (`save*`) cập nhật đồng bộ cả RAM và lưu trữ phần cứng; mọi thao tác xóa/đăng xuất (`delete*`, `clear*`)
///   xóa ngay lập tức trên RAM trước khi hoàn tất xóa phần cứng nhằm ngăn rò rỉ phiên trên các request song song.
class _SecureStorageMemoryCache {
  bool authTokenLoaded = false;
  String? authToken;

  bool refreshCookieLoaded = false;
  String? refreshCookie;

  bool refreshTokenLoaded = false;
  String? refreshToken;

  /// Khi `true` (người dùng bỏ chọn "Ghi nhớ đăng nhập"), token chỉ lưu trên RAM phiên hiện hành
  /// và không ghi xuống ổ đĩa để tắt ứng dụng tự động kết thúc phiên.
  bool ephemeralOnly = false;

  void clearAll() {
    authTokenLoaded = true;
    authToken = null;
    refreshCookieLoaded = true;
    refreshCookie = null;
    refreshTokenLoaded = true;
    refreshToken = null;
  }
}

class SecureStorageService {
  final FlutterSecureStorage _storage;
  final _SecureStorageMemoryCache? _cache;

  const SecureStorageService({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                encryptedSharedPreferences: true,
              ),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock,
              ),
            ),
        _cache = null;

  /// Khởi tạo `SecureStorageService` tích hợp bộ nhớ đệm ghi xuyên thấu trên RAM dành cho `secureStorageProvider`.
  SecureStorageService.withMemoryCache({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                encryptedSharedPreferences: true,
              ),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock,
              ),
            ),
        _cache = _SecureStorageMemoryCache();

  /// Cấu hình chế độ phiên tạm thời trên RAM (phục vụ tùy chọn "Ghi nhớ đăng nhập" trên `LoginScreen`):
  /// Khi `ephemeralOnly == true`, xóa token lưu đĩa hiện hữu và chỉ giữ token trong bộ nhớ phiên.
  Future<void> setEphemeralOnly(bool ephemeralOnly) async {
    final cache = _cache;
    if (cache != null) {
      cache.ephemeralOnly = ephemeralOnly;
    }
    if (ephemeralOnly) {
      await Future.wait([
        _storage.delete(key: AppConstants.storageAuthTokenKey),
        _storage.delete(key: AppConstants.storageRefreshCookieKey),
        _storage.delete(key: AppConstants.storageRefreshTokenKey),
      ]);
    }
  }

  bool get isEphemeralOnly => _cache?.ephemeralOnly ?? false;

  Future<void> saveAuthToken(String token) async {
    final cache = _cache;
    if (cache != null) {
      cache.authToken = token;
      cache.authTokenLoaded = true;
      if (cache.ephemeralOnly) {
        return;
      }
    }
    await _storage.write(key: AppConstants.storageAuthTokenKey, value: token);
  }

  Future<String?> getAuthToken() async {
    final cache = _cache;
    if (cache != null && cache.authTokenLoaded) {
      return cache.authToken;
    }
    final value = await _storage.read(key: AppConstants.storageAuthTokenKey);
    if (cache != null) {
      cache.authToken = value;
      cache.authTokenLoaded = true;
    }
    return value;
  }

  Future<void> deleteAuthToken() async {
    final cache = _cache;
    if (cache != null) {
      cache.authToken = null;
      cache.authTokenLoaded = true;
    }
    await _storage.delete(key: AppConstants.storageAuthTokenKey);
  }

  Future<bool> hasAuthToken() async {
    final token = await getAuthToken();
    return token != null && token.trim().isNotEmpty;
  }

  /// Stores the raw `refreshToken` cookie value received from `Set-Cookie` on Android/iOS.
  Future<void> saveRefreshCookie(String cookieValue) async {
    final trimmed = cookieValue.trim();
    if (trimmed.isEmpty) {
      await deleteRefreshCookie();
      return;
    }
    final cache = _cache;
    if (cache != null) {
      cache.refreshCookie = trimmed;
      cache.refreshCookieLoaded = true;
      if (cache.ephemeralOnly) {
        return;
      }
    }
    await _storage.write(
      key: AppConstants.storageRefreshCookieKey,
      value: trimmed,
    );
  }

  Future<String?> getRefreshCookie() async {
    final cache = _cache;
    if (cache != null && cache.refreshCookieLoaded) {
      return cache.refreshCookie;
    }
    final value =
        await _storage.read(key: AppConstants.storageRefreshCookieKey);
    if (cache != null) {
      cache.refreshCookie = value;
      cache.refreshCookieLoaded = true;
    }
    return value;
  }

  Future<void> deleteRefreshCookie() async {
    final cache = _cache;
    if (cache != null) {
      cache.refreshCookie = null;
      cache.refreshCookieLoaded = true;
    }
    await _storage.delete(key: AppConstants.storageRefreshCookieKey);
  }

  Future<bool> hasRefreshCookie() async {
    final cookie = await getRefreshCookie();
    return cookie != null && cookie.trim().isNotEmpty;
  }

  /// Stores an explicit refresh token when provided via body in supported flows.
  Future<void> saveRefreshToken(String refreshToken) async {
    final trimmed = refreshToken.trim();
    if (trimmed.isEmpty) {
      await deleteRefreshToken();
      return;
    }
    final cache = _cache;
    if (cache != null) {
      cache.refreshToken = trimmed;
      cache.refreshTokenLoaded = true;
      if (cache.ephemeralOnly) {
        return;
      }
    }
    await _storage.write(
      key: AppConstants.storageRefreshTokenKey,
      value: trimmed,
    );
  }

  Future<String?> getRefreshToken() async {
    final cache = _cache;
    if (cache != null && cache.refreshTokenLoaded) {
      return cache.refreshToken;
    }
    final value = await _storage.read(key: AppConstants.storageRefreshTokenKey);
    if (cache != null) {
      cache.refreshToken = value;
      cache.refreshTokenLoaded = true;
    }
    return value;
  }

  Future<void> deleteRefreshToken() async {
    final cache = _cache;
    if (cache != null) {
      cache.refreshToken = null;
      cache.refreshTokenLoaded = true;
    }
    await _storage.delete(key: AppConstants.storageRefreshTokenKey);
  }

  Future<bool> hasRefreshToken() async {
    final token = await getRefreshToken();
    return token != null && token.trim().isNotEmpty;
  }

  /// Clears all authentication & refresh tokens/cookies on logout or session expiration.
  Future<void> clearAuthSession() async {
    if (_cache != null) {
      _cache.ephemeralOnly = false;
      _cache.clearAll();
    }
    await Future.wait([
      deleteAuthToken(),
      deleteRefreshCookie(),
      deleteRefreshToken(),
    ]);
  }

  Future<void> clearAll() async {
    _cache?.clearAll();
    await _storage.deleteAll();
  }

  /// Extracts and securely stores or clears the `refreshToken` cookie from `Set-Cookie`
  /// headers on non-Web platforms (Android/iOS/Desktop).
  ///
  /// On Flutter Web (`kIsWeb`), the browser manages `HttpOnly` cookies directly via
  /// `withCredentials: true`, and JavaScript must never attempt to read `HttpOnly` cookies.
  Future<void> syncRefreshCookieFromHeaders(
    List<String>? setCookieHeaders, {
    bool isWebOverride = kIsWeb,
    DateTime? now,
  }) async {
    if (isWebOverride || setCookieHeaders == null || setCookieHeaders.isEmpty) {
      return;
    }

    for (final rawHeader in setCookieHeaders) {
      final segments = rawHeader
          .split(';')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (segments.isEmpty) continue;

      final nameValue = segments.first;
      final eqIndex = nameValue.indexOf('=');
      if (eqIndex <= 0) continue;

      final cookieName = nameValue.substring(0, eqIndex).trim();
      final cookieValue = nameValue.substring(eqIndex + 1).trim();

      if (cookieName != 'refreshToken' && cookieName != 'refresh_token') {
        continue;
      }

      var isExpired = cookieValue.isEmpty;
      int? maxAge;
      DateTime? expires;
      for (final attr in segments.skip(1)) {
        final lower = attr.toLowerCase();
        if (lower.startsWith('max-age=')) {
          maxAge = int.tryParse(lower.substring('max-age='.length).trim());
        } else if (lower.startsWith('expires=')) {
          try {
            expires = DateFormat('EEE, dd MMM yyyy HH:mm:ss', 'en_US')
                .parseUtc(attr.substring('expires='.length).trim());
          } on FormatException {
            // Ignore malformed expiry attributes, as a browser cookie jar does.
          }
        }
      }
      // RFC 6265: a valid Max-Age takes precedence over Expires.
      isExpired = isExpired ||
          (maxAge != null
              ? maxAge <= 0
              : expires != null &&
                  !expires.isAfter((now ?? DateTime.now()).toUtc()));

      if (isExpired) {
        await deleteRefreshCookie();
        await deleteRefreshToken();
      } else {
        await saveRefreshCookie(cookieValue);
      }
    }
  }
}
