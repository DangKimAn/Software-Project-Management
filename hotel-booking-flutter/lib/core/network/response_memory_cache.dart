import 'dart:async';

/// Mục lưu trữ trong bộ nhớ đệm có hạn dùng TTL (`Time-To-Live`).
class _CacheEntry<T> {
  final T value;
  final DateTime expiresAt;

  const _CacheEntry({required this.value, required this.expiresAt});

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// Bộ nhớ đệm RAM theo chiến lược LRU + TTL tích hợp khử trùng lặp yêu cầu đồng thời (Single-Flight Deduplication).
///
/// Giải thuật tối ưu độ trễ mạng phía client (`LRU-TTL + Single-Flight Cache`):
/// 1. **Truy xuất O(1) theo thứ tự LRU**: `LinkedHashMap` mặc định của Dart bảo toàn thứ tự chèn; khi đọc trúng khóa
///    chưa hết hạn (`!entry.isExpired`), xóa và chèn lại cuối bản đồ để đánh dấu mục vừa dùng gần nhất.
///    Khi vượt trần `maxEntries`, loại bỏ mục lâu không dùng nhất ở đầu bản đồ (`keys.first`).
/// 2. **Single-Flight Request Deduplication**: Nếu nhiều widget/provider cùng gọi một khóa `key` trong khi HTTP request
///    đầu tiên đang bay (`_inFlight.containsKey(key)`), mọi lời gọi sau dùng chung duy nhất `Future` đang chạy thay vì
///    bắn trùng nhiều HTTP request song song lên máy chủ.
/// 3. **Vô hiệu hóa sạch**: Hỗ trợ `invalidatePrefix(prefix)` khi dữ liệu biến đổi và `clear()` khi đăng xuất/chuyển tài khoản.
class ResponseMemoryCache {
  final int maxEntries;
  final Map<String, _CacheEntry<dynamic>> _entries =
      <String, _CacheEntry<dynamic>>{};
  final Map<String, Future<dynamic>> _inFlight = <String, Future<dynamic>>{};
  int _generation = 0;

  ResponseMemoryCache({this.maxEntries = 100});

  /// Đọc giá trị còn hạn từ bộ nhớ đệm theo khóa `key`; trả về `null` nếu không có hoặc đã hết hạn TTL.
  T? get<T>(String key) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (entry.isExpired) {
      _entries.remove(key);
      return null;
    }
    // Đẩy khóa lên cuối bản đồ theo chính sách LRU
    _entries.remove(key);
    _entries[key] = entry;
    return entry.value as T;
  }

  /// Ghi giá trị `value` vào bộ nhớ đệm với thời gian sống `ttl`, tự cắt bớt mục cũ nhất nếu vượt `maxEntries`.
  void put<T>(String key, T value, Duration ttl) {
    if (ttl <= Duration.zero) return;
    _entries.remove(key);
    if (_entries.length >= maxEntries && _entries.isNotEmpty) {
      _entries.remove(_entries.keys.first);
    }
    _entries[key] = _CacheEntry<T>(
      value: value,
      expiresAt: DateTime.now().add(ttl),
    );
  }

  /// Đọc từ bộ nhớ đệm nếu còn hạn; ngược lại gộp yêu cầu đồng thời (Single-Flight) qua `fetcher` và lưu kết quả theo `ttl`.
  Future<T> getOrFetch<T>(
    String key, {
    required Duration ttl,
    required Future<T> Function() fetcher,
    bool bypassCache = false,
  }) async {
    if (!bypassCache) {
      final cached = get<T>(key);
      if (cached != null) {
        return cached;
      }
      final pending = _inFlight[key];
      if (pending != null) {
        return await (pending as Future<T>);
      }
    }

    // Chụp thế hệ `_generation` trước khi gọi mạng để request đang bay không ghi đè dữ liệu cũ sau khi `clear()`/`invalidatePrefix()` đã chạy.
    final generationAtStart = _generation;
    final future = fetcher();
    if (!bypassCache) {
      _inFlight[key] = future;
    }
    try {
      final result = await future;
      if (result != null && generationAtStart == _generation) {
        put<T>(key, result, ttl);
      }
      return result;
    } finally {
      if (identical(_inFlight[key], future)) {
        final _ = _inFlight.remove(key);
      }
    }
  }

  /// Xóa mọi mục bộ nhớ đệm có khóa bắt đầu bằng `prefix` và tăng thế hệ chống ghi đè trễ.
  void invalidatePrefix(String prefix) {
    _generation++;
    _entries.removeWhere((k, _) => k.startsWith(prefix));
  }

  /// Xóa sạch toàn bộ bộ nhớ đệm, tăng thế hệ chống ghi đè trễ và dọn trạng thái yêu cầu đang bay.
  void clear() {
    _generation++;
    _entries.clear();
    _inFlight.clear();
  }

  /// Số lượng mục hiện lưu trong bộ nhớ đệm (dùng cho kiểm thử).
  int get length => _entries.length;
}
