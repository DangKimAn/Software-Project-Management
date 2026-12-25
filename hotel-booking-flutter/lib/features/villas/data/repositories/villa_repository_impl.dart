import 'package:dio/dio.dart';
import '../../../../core/date/booking_date.dart';
import '../../../../core/media/app_media_helper.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/response_memory_cache.dart';
import '../../../../shared/widgets/vung_tau_map_picker.dart';
import '../../domain/entities/nightly_price.dart';
import '../../domain/entities/villa.dart';
import '../../domain/entities/villa_specs.dart';
import '../../domain/repositories/villa_repository.dart';

/// Triển khai kho dữ liệu `VillaRepository` kết nối trực tiếp tới các điểm cuối REST API thực tế
/// (`/api/listings`, `/api/amenities`) thông qua `DioClient` kèm bộ nhớ đệm RAM (LRU + TTL + Single-Flight).
///
/// Production VillaRepository communicating with live Express Backend REST endpoints (/api/listings, /api/amenities).
class VillaRepositoryImpl implements VillaRepository {
  final DioClient _client;
  final ResponseMemoryCache _cache;

  static const Duration _listCacheTtl = Duration(seconds: 45);
  static const Duration _detailCacheTtl = Duration(seconds: 45);
  static const Duration _availabilityCacheTtl = Duration(seconds: 60);
  static const Duration _recommendationsCacheTtl = Duration(seconds: 60);
  static const Duration _amenitiesCacheTtl = Duration(minutes: 5);

  /// Khởi tạo `VillaRepositoryImpl` sử dụng bộ khách mạng `_client` và bộ nhớ đệm RAM `_cache`.
  VillaRepositoryImpl(
    this._client, {
    ResponseMemoryCache? cache,
  }) : _cache = cache ?? ResponseMemoryCache(maxEntries: 160);

  /// Xóa bộ nhớ đệm chi tiết và lịch khả dụng cho một căn biệt thự (dùng sau khi gặp xung đột đặt phòng 409).
  void invalidateAvailabilityCache(String villaId) {
    _cache.invalidatePrefix('avail:$villaId:');
    _cache.invalidatePrefix('unavail:$villaId:');
    _cache.invalidatePrefix('villa:$villaId');
  }

  /// Xây dựng khóa bộ nhớ đệm chuẩn hóa bất biến theo thứ tự khóa từ điển truy vấn.
  String _buildListCacheKey(Map<String, dynamic> queryParams) {
    final sortedKeys = queryParams.keys.toList()..sort();
    final parts = sortedKeys.map((k) => '$k=${queryParams[k]}').join('&');
    return 'list:$parts';
  }

  static const Set<String> _validPropertyTypes = {
    'apartment',
    'villa',
    'hotel',
    'homestay',
  };

  static const Map<String, String> _amenityCodeAliases = {
    'pool': 'pool',
    'hồ bơi': 'pool',
    'ho boi': 'pool',
    'hồ bơi riêng': 'pool',
    'hồ bơi nước mặn': 'pool',
    'wifi': 'wifi',
    'wi-fi': 'wifi',
    'kitchen': 'kitchen',
    'bếp': 'kitchen',
    'bep': 'kitchen',
    'bếp & bbq': 'kitchen',
    'air_conditioner': 'air_conditioner',
    'điều hòa': 'air_conditioner',
    'dieu hoa': 'air_conditioner',
    'máy lạnh': 'air_conditioner',
    'washer': 'washer',
    'máy giặt': 'washer',
    'may giat': 'washer',
    'parking': 'parking',
    'chỗ đậu xe': 'parking',
    'cho dau xe': 'parking',
    'đậu xe ô tô': 'parking',
    'pet_friendly': 'pet_friendly',
    'cho mang thú cưng': 'pet_friendly',
    'thú cưng': 'pet_friendly',
    'thu cung': 'pet_friendly',
    'near_beach': 'near_beach',
    'gần biển': 'near_beach',
    'gan bien': 'near_beach',
    'bbq': 'bbq',
    'có bbq': 'bbq',
    'co bbq': 'bbq',
    'balcony': 'balcony',
    'ban công': 'balcony',
    'ban cong': 'balcony',
    'nice_view': 'nice_view',
    'view đẹp': 'nice_view',
    'view dep': 'nice_view',
    'view biển': 'nice_view',
    'self_checkin': 'self_checkin',
    'tự check-in': 'self_checkin',
    'tu check-in': 'self_checkin',
    'karaoke': 'karaoke',
    'billiards': 'billiards',
    'bàn bida': 'billiards',
    'bida': 'billiards',
    'elevator': 'elevator',
    'thang máy': 'elevator',
  };

  /// Chuẩn hóa chuỗi tên hoặc bí danh tiện ích `raw` sang mã chuẩn backend thông qua bảng `_amenityCodeAliases`.
  static String normalizeAmenityCode(String raw) {
    final trimmed = raw.trim();
    final lower = trimmed.toLowerCase();
    return _amenityCodeAliases[lower] ?? trimmed;
  }

  /// Xây dựng từ điển tham số truy vấn HTTP chuẩn hóa cho điểm cuối `/api/listings`.
  ///
  /// Giải thuật chuẩn hóa tham số tìm kiếm:
  /// 1. Phân giải cụm khu vực `locationGroup` chuẩn tại Vũng Tàu và triệt tiêu từ khóa `q` trùng lặp
  ///    nếu `searchQuery` đang trùng tên với chính `locationGroup` (tránh truy vấn kép thu hẹp sai tập kết quả).
  /// 2. Ánh xạ danh sách `amenities` sang mã snake_case không trùng lặp và kiểm chứng `propertyType` hợp lệ.
  /// 3. Kẹp biên ngày nhận phòng `checkIn` không lùi về quá khứ trước `BookingDate.todayVn()` (UTC+7)
  ///    và bảo đảm bất biến khoảng nửa mở `[checkIn, checkOut)` tối thiểu `1` đêm.
  Map<String, dynamic> _buildSearchQueryParams({
    String? searchQuery,
    String? locationGroup,
    double? lat,
    double? lng,
    int? radius,
    String? propertyType,
    int? priceMin,
    int? priceMax,
    int? minGuests,
    int? bedrooms,
    int? beds,
    int? bathrooms,
    bool? pets,
    List<String>? amenities,
    BookingDate? checkIn,
    BookingDate? checkOut,
    String? sort,
    required int page,
    required int limit,
  }) {
    final canonicalLocationGroup =
        VungTauMapConstants.resolveLocationGroupName(locationGroup) ??
            (locationGroup != null && locationGroup.trim().isNotEmpty
                ? locationGroup.trim()
                : null);

    final trimmedQuery = searchQuery?.trim() ?? '';
    final queryMatchesLocationGroup = canonicalLocationGroup != null &&
        (trimmedQuery.toLowerCase() == canonicalLocationGroup.toLowerCase() ||
            VungTauMapConstants.resolveLocationGroupName(trimmedQuery) ==
                canonicalLocationGroup);

    final normalizedAmenities = amenities
        ?.map(normalizeAmenityCode)
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();

    final normalizedPropertyType = propertyType?.trim().toLowerCase();
    final validPropertyType = normalizedPropertyType != null &&
            _validPropertyTypes.contains(normalizedPropertyType)
        ? normalizedPropertyType
        : null;

    BookingDate? effectiveCheckIn = checkIn;
    BookingDate? effectiveCheckOut = checkOut;
    if (effectiveCheckIn != null && effectiveCheckOut != null) {
      final todayVn = BookingDate.todayVn();
      if (effectiveCheckIn.isBefore(todayVn)) {
        effectiveCheckIn = todayVn;
      }
      if (!effectiveCheckOut.isAfter(effectiveCheckIn)) {
        effectiveCheckOut = effectiveCheckIn.addDays(1);
      }
    } else {
      effectiveCheckIn = null;
      effectiveCheckOut = null;
    }

    return {
      if (trimmedQuery.isNotEmpty &&
          canonicalLocationGroup == null &&
          !queryMatchesLocationGroup)
        'q': trimmedQuery,
      if (canonicalLocationGroup != null)
        'locationGroup': canonicalLocationGroup,
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      if (radius != null && radius > 0) 'radius': radius,
      if (validPropertyType != null) 'propertyType': validPropertyType,
      if (priceMin != null && priceMin > 0) 'priceMin': priceMin,
      if (priceMax != null && priceMax > 0) 'priceMax': priceMax,
      if (minGuests != null && minGuests > 0) 'guests': minGuests,
      if (bedrooms != null && bedrooms > 0) 'bedrooms': bedrooms,
      if (beds != null && beds > 0) 'beds': beds,
      if (bathrooms != null && bathrooms > 0) 'bathrooms': bathrooms,
      if (pets != null) 'pets': pets,
      if (normalizedAmenities != null && normalizedAmenities.isNotEmpty)
        'amenities': normalizedAmenities.join(','),
      if (effectiveCheckIn != null) 'checkIn': effectiveCheckIn.toIsoDate(),
      if (effectiveCheckOut != null) 'checkOut': effectiveCheckOut.toIsoDate(),
      if (sort != null && sort.trim().isNotEmpty) 'sort': sort.trim(),
      'page': page,
      'limit': limit,
    };
  }

  /// Lấy danh sách phẳng các biệt thự bằng cách ủy quyền cho `getVillasPaginated` và trích xuất `items`.
  @override
  Future<List<Villa>> getVillas({
    String? searchQuery,
    String? locationGroup,
    double? lat,
    double? lng,
    int? radius,
    String? propertyType,
    int? priceMin,
    int? priceMax,
    int? minGuests,
    int? bedrooms,
    int? beds,
    int? bathrooms,
    bool? pets,
    List<String>? amenities,
    BookingDate? checkIn,
    BookingDate? checkOut,
    String? sort,
    int page = 1,
    int limit = 20,
    CancelToken? cancelToken,
  }) async {
    final result = await getVillasPaginated(
      searchQuery: searchQuery,
      locationGroup: locationGroup,
      lat: lat,
      lng: lng,
      radius: radius,
      propertyType: propertyType,
      priceMin: priceMin,
      priceMax: priceMax,
      minGuests: minGuests,
      bedrooms: bedrooms,
      beds: beds,
      bathrooms: bathrooms,
      pets: pets,
      amenities: amenities,
      checkIn: checkIn,
      checkOut: checkOut,
      sort: sort,
      page: page,
      limit: limit,
      cancelToken: cancelToken,
    );
    return result.items;
  }

  /// Truy vấn phân trang danh sách biệt thự từ `/api/listings` kết hợp bộ nhớ đệm RAM TTL 45 giây và bộ lọc bảo vệ phía client.
  @override
  Future<PaginatedResult<Villa>> getVillasPaginated({
    String? searchQuery,
    String? locationGroup,
    double? lat,
    double? lng,
    int? radius,
    String? propertyType,
    int? priceMin,
    int? priceMax,
    int? minGuests,
    int? bedrooms,
    int? beds,
    int? bathrooms,
    bool? pets,
    List<String>? amenities,
    BookingDate? checkIn,
    BookingDate? checkOut,
    String? sort,
    int page = 1,
    int limit = 12,
    CancelToken? cancelToken,
  }) async {
    final queryParams = _buildSearchQueryParams(
      searchQuery: searchQuery,
      locationGroup: locationGroup,
      lat: lat,
      lng: lng,
      radius: radius,
      propertyType: propertyType,
      priceMin: priceMin,
      priceMax: priceMax,
      minGuests: minGuests,
      bedrooms: bedrooms,
      beds: beds,
      bathrooms: bathrooms,
      pets: pets,
      amenities: amenities,
      checkIn: checkIn,
      checkOut: checkOut,
      sort: sort,
      page: page,
      limit: limit,
    );
    final cacheKey = _buildListCacheKey(queryParams);
    final cached = _cache.get<PaginatedResult<Villa>>(cacheKey);
    if (cached != null) {
      return cached;
    }

    Future<PaginatedResult<Villa>> fetchFromNetwork() async {
      final response = await _client.dio.get<Map<String, dynamic>>(
        '/api/listings',
        cancelToken: cancelToken,
        queryParameters: queryParams,
      );
      final parsed = DioClient.parsePaginated<Villa>(
        response.data,
        _mapJsonToVilla,
      );
      // Giải thuật lọc dự phòng phía client đồng bộ với tham số truy vấn máy chủ:
      // Bảo đảm kết quả luôn thỏa mãn ngưỡng tối thiểu bedrooms/beds/bathrooms và chính sách thú cưng (khi có dữ liệu rules).
      final filteredItems = parsed.items.where((villa) {
        if (bedrooms != null &&
            bedrooms > 0 &&
            villa.specs.bedrooms < bedrooms) {
          return false;
        }
        if (beds != null && beds > 0 && villa.specs.beds < beds) {
          return false;
        }
        if (bathrooms != null &&
            bathrooms > 0 &&
            villa.specs.bathrooms < bathrooms) {
          return false;
        }
        if (pets == true && villa.rules != null && !villa.rules!.allowPets) {
          return false;
        }
        return true;
      }).toList();
      return PaginatedResult<Villa>(
        items: filteredItems,
        pagination: parsed.pagination,
      );
    }

    try {
      if (cancelToken == null) {
        return await _cache.getOrFetch<PaginatedResult<Villa>>(
          cacheKey,
          ttl: _listCacheTtl,
          fetcher: fetchFromNetwork,
        );
      }
      final fresh = await fetchFromNetwork();
      _cache.put<PaginatedResult<Villa>>(cacheKey, fresh, _listCacheTtl);
      return fresh;
    } catch (e) {
      throw DioClient.handleError(e);
    }
  }

  /// Tải chi tiết biệt thự từ `/api/listings/:id` song song với lịch kín phòng gộp 6 tháng (`1 RTT`) và bộ nhớ đệm Single-Flight.
  ///
  /// Giải thuật giảm độ trễ trang chi tiết từ 8 request xuống tối đa 2 request song song (`1 RTT` + RAM Cache):
  /// 1. Kiểm tra bộ nhớ đệm RAM `villa:$id` (TTL 45s) và gộp Single-Flight khi nhiều provider cùng đọc một mã căn.
  /// 2. Bắn song song `GET /api/listings/:id` và `getUnavailableDates(id, monthsAhead: 6)` (chỉ 1 HTTP batch request).
  /// 3. Tận dụng nội quy (`checkInFrom`, `checkOutBefore`, `smokingAllowed`, `petsAllowed`, `partyAllowed`, `quietHours`)
  ///    đã được nhúng trực tiếp trong phản hồi chi tiết từ backend để bỏ qua hoàn toàn request `/rules` dư thừa;
  ///    chỉ gọi dự phòng `getVillaRules(id)` nếu máy chủ chưa trả kèm trường nội quy.
  @override
  Future<Villa?> getVillaById(String id) async {
    try {
      return await _cache.getOrFetch<Villa?>(
        'villa:$id',
        ttl: _detailCacheTtl,
        fetcher: () async {
          final detailFuture =
              _client.dio.get<Map<String, dynamic>>('/api/listings/$id');
          final unavailableFuture = getUnavailableDates(id, monthsAhead: 6)
              .catchError((_) => <String>{});

          final response = await detailFuture;
          final body = response.data;
          final data = (body?['data'] as Map<String, dynamic>?) ?? body;
          if (data == null) return null;
          var villa = _mapJsonToVilla(data);

          final unavailable = await unavailableFuture;
          final rules = villa.rules ??
              await getVillaRules(id).catchError((_) => const VillaRules());

          return villa.copyWith(
            bookedDatesIso:
                unavailable.isNotEmpty ? unavailable : villa.bookedDatesIso,
            rules: rules,
          );
        },
      );
    } catch (e) {
      throw DioClient.handleError(e);
    }
  }

  /// Tải nội quy lưu trú từ `/api/listings/:id/rules` với cơ chế lùi về `VillaRules` mặc định khi lỗi.
  @override
  Future<VillaRules> getVillaRules(String villaId) async {
    try {
      final response = await _client.dio
          .get<Map<String, dynamic>>('/api/listings/$villaId/rules');
      final data = DioClient.unwrapEnvelope(response.data);
      if (data is Map<String, dynamic>) {
        return VillaRules.fromJson(data);
      }
      return const VillaRules();
    } catch (_) {
      return const VillaRules();
    }
  }

  /// Truy vấn danh sách biệt thự gợi ý tương đồng từ điểm cuối hợp lệ `GET /api/listings` (lọc cùng loại hình/khu vực, loại trừ chính `villaId`).
  ///
  /// Giải thuật thay thế điểm cuối 404 `/recommendations`:
  /// Tận dụng chi tiết `villa:$villaId` đang có trong `_cache` để ưu tiên truy vấn cùng `propertyType`,
  /// loại trừ chính `villaId` và cắt đúng `limit` căn gợi ý khả dụng.
  @override
  Future<List<Villa>> getRecommendations(
    String villaId, {
    int limit = 4,
  }) async {
    final safeLimit = limit.clamp(1, 20);
    try {
      return await _cache.getOrFetch<List<Villa>>(
        'recs:$villaId:$safeLimit',
        ttl: _recommendationsCacheTtl,
        fetcher: () async {
          final current = _cache.get<Villa?>('villa:$villaId');
          final fetchLimit = (safeLimit + 2).clamp(1, 50);
          final candidates = await getVillas(
            propertyType: current?.propertyType,
            page: 1,
            limit: fetchLimit,
          );
          final filtered = candidates
              .where((item) => item.id.trim() != villaId.trim())
              .take(safeLimit)
              .toList();
          if (filtered.length >= safeLimit || current?.propertyType == null) {
            return filtered;
          }
          final fallback = await getVillas(
            page: 1,
            limit: fetchLimit,
          );
          final seen = <String>{villaId.trim(), ...filtered.map((e) => e.id)};
          for (final item in fallback) {
            if (seen.add(item.id)) {
              filtered.add(item);
              if (filtered.length >= safeLimit) break;
            }
          }
          return filtered;
        },
      );
    } catch (_) {
      return const [];
    }
  }

  /// Trích xuất khóa bộ nhớ đệm tháng dương lịch cho lịch khả dụng dùng chung giữa `getUnavailableDates` và `getNightlyPrices`.
  String _availabilityMonthKey(String villaId, int year, int month) =>
      'avail:$villaId:$year-$month';

  /// Phân tách và lưu mảng `days` theo từng `(year, month)` vào `_cache` để `getNightlyPrices` tái sử dụng tức thì ở 0ms.
  void _cacheDaysByMonth(
    String villaId,
    List<Map<String, dynamic>> days, {
    int? fallbackYear,
    int? fallbackMonth,
  }) {
    final grouped = <({int year, int month}), List<Map<String, dynamic>>>{};
    for (final item in days) {
      final dateStr = item['date']?.toString();
      final parsed = dateStr != null ? BookingDate.tryParse(dateStr) : null;
      if (parsed != null) {
        final key = (year: parsed.year, month: parsed.month);
        grouped.putIfAbsent(key, () => <Map<String, dynamic>>[]).add(item);
      }
    }
    if (grouped.isEmpty && fallbackYear != null && fallbackMonth != null) {
      _cache.put<List<Map<String, dynamic>>>(
        _availabilityMonthKey(villaId, fallbackYear, fallbackMonth),
        days,
        _availabilityCacheTtl,
      );
      return;
    }
    for (final entry in grouped.entries) {
      _cache.put<List<Map<String, dynamic>>>(
        _availabilityMonthKey(villaId, entry.key.year, entry.key.month),
        entry.value,
        _availabilityCacheTtl,
      );
    }
  }

  /// Quét lịch khả dụng của `monthsAhead` tháng tiếp theo bằng 1 yêu cầu gộp duy nhất (`months=N`) kèm bộ nhớ đệm dùng chung.
  ///
  /// Giải thuật gộp truy vấn lịch khả dụng đa tháng (Batched Calendar Fetch & Shared Month Cache):
  /// 1. Nếu toàn bộ `monthsAhead` tháng đều đã nằm trong `_cache`, trích lọc ngày kín phòng ngay trên RAM (0 HTTP request).
  /// 2. Ngược lại, dùng Single-Flight gửi 1 yêu cầu gộp `?month=M&year=Y&months=$monthsAhead` tới backend.
  /// 3. Nhóm kết quả `days` theo từng tháng và ghi vào `_cache` để `getNightlyPrices` sử dụng lại không cần gọi mạng.
  /// 4. Nếu máy chủ cũ chỉ trả đúng 1 tháng đơn lẻ (`data['months'] == null` nhưng có `data['month']`), tự động tải bù
  ///    song song các tháng còn thiếu bằng `Future.wait` để đảm bảo tương thích ngược 100%.
  @override
  Future<Set<String>> getUnavailableDates(
    String villaId, {
    int monthsAhead = 6,
  }) async {
    final now = BookingDate.todayVn();
    final clampedMonths = monthsAhead.clamp(1, 6);
    final targetMonths = [
      for (var offset = 0; offset < clampedMonths; offset++)
        DateTime.utc(now.year, now.month + offset, 1),
    ];

    // Kiểm tra nhanh nếu tất cả các tháng mục tiêu đều đã được nạp sẵn trên RAM
    final allCached = targetMonths.every(
      (m) =>
          _cache.get<List<Map<String, dynamic>>>(
            _availabilityMonthKey(villaId, m.year, m.month),
          ) !=
          null,
    );
    if (allCached) {
      final unavailable = <String>{};
      for (final m in targetMonths) {
        final days = _cache.get<List<Map<String, dynamic>>>(
              _availabilityMonthKey(villaId, m.year, m.month),
            ) ??
            const [];
        for (final item in days) {
          final isAvail = item['isAvailable'] as bool? ??
              (item['is_available'] as bool? ?? true);
          final dateStr = item['date']?.toString();
          if (!isAvail && dateStr != null && dateStr.isNotEmpty) {
            unavailable.add(dateStr);
          }
        }
      }
      return unavailable;
    }

    return _cache.getOrFetch<Set<String>>(
      'unavail:$villaId:${now.year}-${now.month}:$clampedMonths',
      ttl: _availabilityCacheTtl,
      fetcher: () async {
        final unavailable = <String>{};
        void collectFromDays(List<Map<String, dynamic>> days) {
          for (final item in days) {
            final isAvail = item['isAvailable'] as bool? ??
                (item['is_available'] as bool? ?? true);
            final dateStr = item['date']?.toString();
            if (!isAvail && dateStr != null && dateStr.isNotEmpty) {
              unavailable.add(dateStr);
            }
          }
        }

        try {
          final first = targetMonths.first;
          final response = await _client.dio.get<Map<String, dynamic>>(
            '/api/listings/$villaId/availability',
            queryParameters: {
              'month': first.month,
              'year': first.year,
              if (clampedMonths > 1) 'months': clampedMonths,
            },
          );
          final data = DioClient.unwrapEnvelope(response.data);
          if (data is Map<String, dynamic> && data['days'] is List) {
            final days = (data['days'] as List<dynamic>)
                .whereType<Map<String, dynamic>>()
                .toList();
            collectFromDays(days);
            _cacheDaysByMonth(
              villaId,
              days,
              fallbackYear: first.year,
              fallbackMonth: first.month,
            );

            // Dự phòng tương thích ngược nếu máy chủ cũ bỏ qua tham số `months` và chỉ trả 1 tháng cụ thể
            final returnedMonths = (data['months'] as num?)?.toInt();
            final serverScopedSingleMonth =
                returnedMonths == null && data['month'] != null;
            if (serverScopedSingleMonth && targetMonths.length > 1) {
              final remaining = targetMonths.skip(1);
              await Future.wait(
                remaining.map((target) async {
                  try {
                    final res = await _client.dio.get<Map<String, dynamic>>(
                      '/api/listings/$villaId/availability',
                      queryParameters: {
                        'month': target.month,
                        'year': target.year,
                      },
                    );
                    final monthData = DioClient.unwrapEnvelope(res.data);
                    if (monthData is Map<String, dynamic> &&
                        monthData['days'] is List) {
                      final monthDays = (monthData['days'] as List<dynamic>)
                          .whereType<Map<String, dynamic>>()
                          .toList();
                      collectFromDays(monthDays);
                      _cacheDaysByMonth(
                        villaId,
                        monthDays,
                        fallbackYear: target.year,
                        fallbackMonth: target.month,
                      );
                    }
                  } catch (_) {}
                }),
              );
            }
          }
        } catch (_) {}

        return unavailable;
      },
    );
  }

  /// Truy vấn và trích lọc danh sách giá theo từng đêm `NightlyPrice` trong khoảng lưu trú nửa mở `[checkIn, checkOut)`.
  ///
  /// Giải thuật tái sử dụng bộ nhớ đệm tháng và tải song song (`Shared Cache + Parallel Month Fetch`):
  /// 1. **Gom tập tháng dương lịch (`months`)** theo thứ tự thời gian tăng dần để kết quả luôn đúng thứ tự đêm.
  /// 2. **Ưu tiên đọc RAM `_cache`**: Mọi tháng đã được `getUnavailableDates` nạp sẵn khi mở trang chi tiết sẽ trả về tức thì ở 0ms.
  /// 3. **Tải song song các tháng còn thiếu**: Chỉ gọi `/api/listings/:id/availability?month=M&year=Y` đồng thời qua `Future.wait`
  ///    cho các tháng chưa có trong RAM rồi lưu vào `_cache` (TTL 60s).
  /// 4. **Lọc nghiêm ngặt theo khoảng nửa mở `[checkIn, checkOut)`**: Chỉ giữ `checkIn <= d < checkOut`.
  @override
  Future<List<NightlyPrice>> getNightlyPrices({
    required String villaId,
    required BookingDate checkIn,
    required BookingDate checkOut,
  }) async {
    try {
      final monthSet = <({int year, int month})>{};
      var cursor = checkIn;
      while (!cursor.isAfter(checkOut)) {
        monthSet.add((year: cursor.year, month: cursor.month));
        cursor = cursor.addDays(15);
      }
      monthSet.add((year: checkOut.year, month: checkOut.month));
      final sortedMonths = monthSet.toList()
        ..sort((a, b) => a.year != b.year
            ? a.year.compareTo(b.year)
            : a.month.compareTo(b.month));

      final daysByMonth = await Future.wait(
        sortedMonths.map((m) async {
          final key = _availabilityMonthKey(villaId, m.year, m.month);
          return _cache.getOrFetch<List<Map<String, dynamic>>>(
            key,
            ttl: _availabilityCacheTtl,
            fetcher: () async {
              final response = await _client.dio.get<Map<String, dynamic>>(
                '/api/listings/$villaId/availability',
                queryParameters: {
                  'month': m.month,
                  'year': m.year,
                },
              );
              final body = response.data;
              final dataObj = body?['data'] as Map<String, dynamic>?;
              final daysList = (dataObj?['days'] as List<dynamic>?) ?? const [];
              return daysList.whereType<Map<String, dynamic>>().toList();
            },
          );
        }),
      );

      final allDays = <NightlyPrice>[];
      for (final daysList in daysByMonth) {
        for (final map in daysList) {
          final dateStr = map['date']?.toString() ?? checkIn.toIsoDate();
          final parsedDate = BookingDate.parse(dateStr);
          if (!parsedDate.isBefore(checkIn) && parsedDate.isBefore(checkOut)) {
            final available = map['isAvailable'] as bool? ??
                (map['is_available'] as bool? ?? true);
            allDays.add(
              NightlyPrice(
                date: parsedDate,
                priceVnd: (map['price'] as num?)?.toInt() ?? 0,
                isWeekend: parsedDate.isWeekend,
                isAvailable: available,
                note: available ? (map['note'] as String?) : null,
              ),
            );
          }
        }
      }

      return allDays;
    } catch (e) {
      throw DioClient.handleError(e);
    }
  }

  /// Kiểm tra tính khả dụng xuyên suốt khoảng nửa mở `[checkIn, checkOut)` dựa trên dữ liệu `getNightlyPrices`.
  @override
  Future<bool> checkAvailability({
    required String villaId,
    required BookingDate checkIn,
    required BookingDate checkOut,
  }) async {
    try {
      final prices = await getNightlyPrices(
        villaId: villaId,
        checkIn: checkIn,
        checkOut: checkOut,
      );
      if (prices.isEmpty) return true;
      return prices.every((p) => p.isAvailable);
    } catch (e) {
      throw DioClient.handleError(e);
    }
  }

  /// Tải danh mục tiện ích chuẩn từ `/api/amenities` phục vụ đồng bộ bộ lọc tìm kiếm (có bộ nhớ đệm RAM 5 phút).
  @override
  Future<List<Map<String, dynamic>>> getAmenitiesCatalog() async {
    try {
      return await _cache.getOrFetch<List<Map<String, dynamic>>>(
        'amenities:catalog',
        ttl: _amenitiesCacheTtl,
        fetcher: () async {
          final response =
              await _client.dio.get<Map<String, dynamic>>('/api/amenities');
          final data = DioClient.unwrapEnvelope(response.data);
          if (data is List) {
            return data.whereType<Map<String, dynamic>>().toList();
          }
          if (data is Map<String, dynamic> && data['items'] is List) {
            return (data['items'] as List)
                .whereType<Map<String, dynamic>>()
                .toList();
          }
          return const [];
        },
      );
    } catch (_) {
      return const [];
    }
  }

  /// Ánh xạ đối tượng JSON đa định dạng từ backend thành thực thể miền `Villa` chuẩn hóa.
  ///
  /// Giải thuật ánh xạ và chuỗi lùi dự phòng (Multi-Schema Mapping & Fallback Chain):
  /// - **Địa chỉ**: Hợp nhất từ `address`, `addressSummary` hoặc ghép chuỗi `addressLine, ward, district, city`.
  /// - **Bộ ảnh xác thực**: Thay thế tự động mọi ảnh kho mẫu bằng bộ ảnh nội bộ đã tuyển chọn qua
  ///   `AppMediaHelper.bundledGalleryForListing` nhằm giữ đúng chất lượng thị giác của thương hiệu.
  /// - **Giá & phụ phí**: Đồng bộ linh hoạt cả khóa `camelCase` và `snake_case`, giữ nguyên `basePriceVnd = null`
  ///   khi máy chủ chưa công bố giá xác thực.
  /// - **Huy hiệu ưu tiên (`badges`)**: Tự động suy diễn nhãn `featured`, `nearBeach`, `saltwater`, `group`
  ///   từ điểm đánh giá, khoảng cách biển, loại hồ bơi và sức chứa khách.
  Villa _mapJsonToVilla(Map<String, dynamic> json) {
    final listingId = (json['listingId'] ?? json['id'])?.toString() ?? '';
    final title = json['title']?.toString() ?? (json['name']?.toString() ?? '');
    final description = json['description']?.toString() ?? '';
    final basePrice = (json['basePrice'] ?? json['base_price_vnd']) as num?;
    final weekendPrice =
        (json['weekendPrice'] ?? json['saturday_price_vnd']) as num?;

    // Extract address & location fields
    String address = json['address']?.toString() ?? '';
    String? ward = json['ward']?.toString();
    String? district = json['district']?.toString();
    String? city = json['city']?.toString();
    final addrSummary = json['addressSummary'] as Map<String, dynamic>?;
    if (addrSummary != null) {
      ward ??= addrSummary['ward']?.toString();
      district ??= addrSummary['district']?.toString();
      city ??= addrSummary['city']?.toString();
      if (address.isEmpty) {
        final parts = [
          addrSummary['addressLine'],
          addrSummary['ward'],
          addrSummary['district'],
          addrSummary['city'],
        ]
            .where((e) => e != null && e.toString().trim().isNotEmpty)
            .map((e) => e.toString().trim());
        address = parts.join(', ');
      }
    } else if (address.isEmpty) {
      final parts = [
        json['addressLine'],
        json['ward'],
        json['district'],
        json['city'],
      ]
          .where((e) => e != null && e.toString().trim().isNotEmpty)
          .map((e) => e.toString().trim());
      address = parts.join(', ');
    }

    final latitude = ((json['latitude'] ?? json['lat']) as num?)?.toDouble();
    final longitude = ((json['longitude'] ?? json['lng']) as num?)?.toDouble();
    final propertyType =
        (json['propertyType'] ?? json['property_type'] ?? 'villa').toString();

    // Extract images & structured VillaImage list, replacing any stock Unsplash URLs
    // with curated bundled assets in `assets/images/`.
    final fallbackGallery = AppMediaHelper.bundledGalleryForListing(
      listingId,
      title: title,
      address: address,
    );
    final imageUrls = <String>[];
    final villaImages = <VillaImage>[];
    if (json['images'] is List) {
      var idx = 0;
      for (final img in json['images'] as List<dynamic>) {
        if (img is Map<String, dynamic> && img['url'] != null) {
          final parsed = VillaImage.fromJson(img);
          final resolvedUrl = AppMediaHelper.isStockPlaceholderUrl(parsed.url)
              ? fallbackGallery[idx % fallbackGallery.length]
              : parsed.url;
          villaImages.add(
            VillaImage(
              imageId: parsed.imageId,
              url: resolvedUrl,
              type: parsed.type,
              typeConfidence: parsed.typeConfidence,
              typeSource: parsed.typeSource,
              sortOrder: parsed.sortOrder,
              isCover: parsed.isCover,
            ),
          );
          imageUrls.add(resolvedUrl);
          idx++;
        } else if (img is String) {
          final resolvedUrl = AppMediaHelper.isStockPlaceholderUrl(img)
              ? fallbackGallery[idx % fallbackGallery.length]
              : img;
          imageUrls.add(resolvedUrl);
          villaImages.add(
            VillaImage(
              imageId: '${listingId}_$idx',
              url: resolvedUrl,
              sortOrder: idx,
              isCover: idx == 0,
            ),
          );
          idx++;
        }
      }
    }
    if (imageUrls.isEmpty) {
      final cover = json['coverImage'];
      if (cover is Map<String, dynamic> && cover['url'] != null) {
        final rawUrl = cover['url'].toString();
        final url = AppMediaHelper.isStockPlaceholderUrl(rawUrl)
            ? fallbackGallery.first
            : rawUrl;
        imageUrls.add(url);
        villaImages.add(VillaImage(imageId: 'cover', url: url, isCover: true));
      } else if (json['imageUrl'] != null) {
        final rawUrl = json['imageUrl'].toString();
        final url = AppMediaHelper.isStockPlaceholderUrl(rawUrl)
            ? fallbackGallery.first
            : rawUrl;
        imageUrls.add(url);
        villaImages.add(VillaImage(imageId: 'cover', url: url, isCover: true));
      } else if (json['image_urls'] is List) {
        var idx = 0;
        for (final u in (json['image_urls'] as List)) {
          final rawUrl = u.toString();
          final url = AppMediaHelper.isStockPlaceholderUrl(rawUrl)
              ? fallbackGallery[idx % fallbackGallery.length]
              : rawUrl;
          imageUrls.add(url);
          villaImages.add(
            VillaImage(
              imageId: '${listingId}_$idx',
              url: url,
              sortOrder: idx,
              isCover: idx == 0,
            ),
          );
          idx++;
        }
      } else {
        for (var idx = 0; idx < fallbackGallery.length; idx++) {
          final url = fallbackGallery[idx];
          imageUrls.add(url);
          villaImages.add(
            VillaImage(
              imageId: '${listingId}_$idx',
              url: url,
              sortOrder: idx,
              isCover: idx == 0,
            ),
          );
        }
      }
    }

    // Extract rating
    double rating = 5.0;
    int reviewCount = 0;
    if (json['ratingSummary'] is Map) {
      final rs = json['ratingSummary'] as Map<String, dynamic>;
      rating = (rs['avgRating'] as num?)?.toDouble() ?? 5.0;
      reviewCount = (rs['reviewCount'] as num?)?.toInt() ?? 0;
    } else {
      final rawRating = json['ratingAvg'] ?? json['rating'];
      rating = (rawRating is num) ? rawRating.toDouble() : 5.0;
      final rawCount = json['reviewCount'] ?? json['review_count'];
      reviewCount = (rawCount is num) ? rawCount.toInt() : 0;
    }

    // Extract amenities
    final amenitiesList = <String>[];
    if (json['amenities'] is List) {
      for (final a in json['amenities'] as List<dynamic>) {
        if (a is Map<String, dynamic> && a['name'] != null) {
          amenitiesList.add(a['name'].toString());
        } else if (a is String) {
          amenitiesList.add(a);
        }
      }
    }

    // Extract specs
    final specs = _parseSpecs(json);

    // Pricing & policy fields per `booking-pricing.service.ts`
    final cleaningFee =
        ((json['cleaningFee'] ?? json['cleaning_fee']) as num?)?.toInt() ?? 0;
    final serviceFee =
        ((json['serviceFee'] ?? json['service_fee']) as num?)?.toInt() ?? 0;
    final rawServiceFeePct =
        ((json['serviceFeePct'] ?? json['service_fee_pct']) as num?)
            ?.toDouble();
    final serviceFeePct = rawServiceFeePct ?? (serviceFee > 0 ? null : 10.0);
    final extraGuestFee =
        ((json['extraGuestFee'] ?? json['extra_guest_fee']) as num?)?.toInt() ??
            0;
    final includedGuests =
        ((json['includedGuests'] ?? json['included_guests']) as num?)
                ?.toInt() ??
            (specs.maxGuests > 0 ? specs.maxGuests : 2);
    final rawSurcharge =
        (json['surchargeAmount'] ?? json['weekendSurchargeAmount']) as num?;
    final surchargeAmount = rawSurcharge?.toInt() ?? 0;

    final minNights =
        ((json['minNights'] ?? json['min_nights']) as num?)?.toInt() ?? 1;
    final maxNights =
        ((json['maxNights'] ?? json['max_nights']) as num?)?.toInt() ?? 30;
    final instantBook = (json['instantBook'] ??
            json['instantBookEnabled'] ??
            json['instant_book']) as bool? ??
        true;
    final cancellationPolicy = (json['cancellationPolicy'] ??
            json['cancellation_policy'] ??
            'moderate')
        .toString();
    final status = (json['status'] ?? 'approved').toString();

    // Host info
    VillaHostInfo? hostInfo;
    if (json['host'] is Map<String, dynamic>) {
      hostInfo = VillaHostInfo.fromJson(json['host'] as Map<String, dynamic>);
    } else if (json['hostId'] != null || json['hostName'] != null) {
      hostInfo = VillaHostInfo(
        hostId: (json['hostId'] ?? '').toString(),
        fullName: (json['hostName'] ?? 'Chủ nhà').toString(),
        avatarUrl: json['hostAvatar']?.toString(),
      );
    }

    // Rules if embedded (either nested `rules` object or flattened top-level policy fields from GET /api/listings/:id)
    VillaRules? rules;
    if (json['rules'] is Map<String, dynamic>) {
      rules = VillaRules.fromJson(json['rules'] as Map<String, dynamic>);
    } else if (json.containsKey('smokingAllowed') ||
        json.containsKey('petsAllowed') ||
        json.containsKey('partyAllowed') ||
        json.containsKey('quietHours')) {
      rules = VillaRules.fromJson(json);
    }

    // Badges
    final badges = <VillaBadgeType>[];
    if (specs.beachDistanceMeters != null &&
        specs.beachDistanceMeters! <= 200) {
      badges.add(VillaBadgeType.nearBeach);
    }
    if (specs.hasSaltwaterPool) {
      badges.add(VillaBadgeType.saltwater);
    }
    if (specs.maxGuests >= 15) {
      badges.add(VillaBadgeType.group);
    }
    if (rating >= 4.8 && reviewCount >= 5) {
      badges.insert(0, VillaBadgeType.featured);
    }

    return Villa(
      id: listingId,
      code: 'VILLA-$listingId',
      name: title,
      tagline:
          json['tagline']?.toString() ?? 'Biệt thự nghỉ dưỡng cao cấp Vũng Tàu',
      address: address.isNotEmpty ? address : 'Thành phố Vũng Tàu',
      ward: ward,
      district: district,
      city: city,
      latitude: latitude,
      longitude: longitude,
      propertyType: propertyType,
      description: description,
      imageUrls: imageUrls,
      images: villaImages,
      specs: specs,
      basePriceVnd: basePrice?.toInt(),
      saturdayPriceVnd: weekendPrice?.toInt(),
      cleaningFeeVnd: cleaningFee,
      serviceFeeVnd: serviceFee,
      serviceFeePct: serviceFeePct,
      extraGuestFeeVnd: extraGuestFee,
      includedGuests: includedGuests,
      surchargeAmountVnd: surchargeAmount,
      minNights: minNights,
      maxNights: maxNights,
      instantBook: instantBook,
      cancellationPolicy: cancellationPolicy,
      status: status,
      host: hostInfo,
      rules: rules,
      rating: rating,
      reviewCount: reviewCount,
      badges: badges,
      amenities: amenitiesList,
      bookedDatesIso: const {},
    );
  }

  /// Trích xuất bộ thông số kỹ thuật `VillaSpecs` từ nhánh con `specs` hoặc suy diễn từ trường phẳng và từ khóa tiện ích.
  VillaSpecs _parseSpecs(Map<String, dynamic> json) {
    final specsJson = json['specs'] as Map<String, dynamic>?;
    if (specsJson != null) {
      return VillaSpecs(
        bedrooms: (specsJson['bedrooms'] as num?)?.toInt() ?? 0,
        beds: (specsJson['beds'] as num?)?.toInt() ?? 0,
        maxGuests: ((specsJson['max_guests'] ?? specsJson['maxGuests']) as num?)
                ?.toInt() ??
            0,
        bathrooms: (specsJson['bathrooms'] as num?)?.toInt() ?? 0,
        beachDistanceMeters:
            (specsJson['beach_distance_meters'] as num?)?.toInt(),
        hasPrivatePool: specsJson['has_private_pool'] as bool? ?? false,
        hasSaltwaterPool: specsJson['has_saltwater_pool'] as bool? ?? false,
        hasBbqKitchen: specsJson['has_bbq_kitchen'] as bool? ?? false,
        hasParking: specsJson['has_parking'] as bool? ?? false,
        poolAreaM2: (specsJson['pool_area_m2'] as num?)?.toDouble(),
      );
    }

    final bedrooms = (json['bedrooms'] as num?)?.toInt() ?? 0;
    final beds = (json['beds'] as num?)?.toInt() ?? 0;
    final rawGuests = json['maxGuests'] ?? json['max_guests'];
    final maxGuests = (rawGuests is num) ? rawGuests.toInt() : 0;
    final bathrooms = (json['bathrooms'] as num?)?.toInt() ?? 0;
    final distanceMeters = (json['distanceMeters'] as num?)?.toInt();

    final amenitiesText = (json['amenities']?.toString() ?? '').toLowerCase();
    final hasPool =
        amenitiesText.contains('hồ bơi') || amenitiesText.contains('pool');
    final hasSalt = amenitiesText.contains('nước mặn') ||
        amenitiesText.contains('saltwater');
    final hasBbq =
        amenitiesText.contains('bbq') || amenitiesText.contains('bếp');
    final hasParking =
        amenitiesText.contains('đậu xe') || amenitiesText.contains('parking');

    return VillaSpecs(
      bedrooms: bedrooms,
      beds: beds,
      maxGuests: maxGuests,
      bathrooms: bathrooms,
      beachDistanceMeters: distanceMeters,
      hasPrivatePool: hasPool,
      hasSaltwaterPool: hasSalt,
      hasBbqKitchen: hasBbq,
      hasParking: hasParking,
    );
  }
}
