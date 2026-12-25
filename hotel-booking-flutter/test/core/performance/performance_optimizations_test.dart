import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotel_booking_flutter/core/constants/app_constants.dart';
import 'package:hotel_booking_flutter/core/date/booking_date.dart';
import 'package:hotel_booking_flutter/core/network/dio_client.dart';
import 'package:hotel_booking_flutter/core/network/response_memory_cache.dart';
import 'package:hotel_booking_flutter/core/security/secure_storage_service.dart';
import 'package:hotel_booking_flutter/features/villas/data/repositories/villa_repository_impl.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_image.dart';
import 'package:hotel_booking_flutter/shared/widgets/isolated_countdown_text.dart';

/// Bộ giả lập `FlutterSecureStorage` đếm chính xác số lượt đọc/ghi phần cứng
/// nhằm kiểm chứng bộ nhớ đệm RAM ghi xuyên thấu của `SecureStorageService.withMemoryCache`.
class _CountingSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = <String, String>{};
  int readCount = 0;
  int writeCount = 0;
  int deleteCount = 0;

  _CountingSecureStorage([Map<String, String>? initial]) {
    if (initial != null) {
      _store.addAll(initial);
    }
  }

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    readCount++;
    return _store[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    writeCount++;
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deleteCount++;
    _store.remove(key);
  }

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _store.clear();
  }
}

/// Bộ giả lập `HttpClientAdapter` đếm số lượt gọi HTTP tới từng đường dẫn
/// để kiểm chứng gom lịch đa tháng (`months=6`) và dùng chung cache với `getNightlyPrices`.
class _CountingHttpAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  _CountingHttpAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, dynamic> payload) {
  final bytes = utf8.encode(jsonEncode(payload));
  return ResponseBody.fromBytes(
    bytes,
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  group('SecureStorageService write-through RAM cache', () {
    test(
      'reads underlying hardware storage once for repeated token lookups and clears immediately on logout',
      () async {
        final raw = _CountingSecureStorage({
          AppConstants.storageAuthTokenKey: 'jwt-initial',
        });
        final service = SecureStorageService.withMemoryCache(storage: raw);

        final t1 = await service.getAuthToken();
        final t2 = await service.getAuthToken();
        final t3 = await service.getAuthToken();

        expect(t1, 'jwt-initial');
        expect(t2, 'jwt-initial');
        expect(t3, 'jwt-initial');
        expect(raw.readCount, 1);

        await service.saveAuthToken('jwt-rotated');
        expect(await service.getAuthToken(), 'jwt-rotated');
        expect(raw.readCount, 1);
        expect(raw.writeCount, 1);

        await service.clearAuthSession();
        expect(await service.getAuthToken(), isNull);
        expect(raw.readCount, 1);
      },
    );
  });

  group('ResponseMemoryCache LRU + TTL + Single-Flight', () {
    test('deduplicates concurrent fetches with Single-Flight and caches result',
        () async {
      final cache = ResponseMemoryCache(maxEntries: 8);
      var fetchCalls = 0;
      final completer = Completer<String>();

      final f1 = cache.getOrFetch<String>(
        'villa:101',
        ttl: const Duration(seconds: 30),
        fetcher: () {
          fetchCalls++;
          return completer.future;
        },
      );
      final f2 = cache.getOrFetch<String>(
        'villa:101',
        ttl: const Duration(seconds: 30),
        fetcher: () {
          fetchCalls++;
          return completer.future;
        },
      );

      completer.complete('ok-payload');
      final results = await Future.wait([f1, f2]);
      expect(results, ['ok-payload', 'ok-payload']);
      expect(fetchCalls, 1);

      final cached = await cache.getOrFetch<String>(
        'villa:101',
        ttl: const Duration(seconds: 30),
        fetcher: () async {
          fetchCalls++;
          return 'should-not-run';
        },
      );
      expect(cached, 'ok-payload');
      expect(fetchCalls, 1);
    });

    test(
        'evicts least-recently-used entry when exceeding maxEntries and honors TTL',
        () async {
      final cache = ResponseMemoryCache(maxEntries: 2);
      cache.put<String>('a', '1', const Duration(seconds: 30));
      cache.put<String>('b', '2', const Duration(seconds: 30));
      // Chạm khóa 'a' để 'b' trở thành khóa cũ nhất (LRU)
      expect(cache.get<String>('a'), '1');

      cache.put<String>('c', '3', const Duration(seconds: 30));
      expect(cache.get<String>('a'), '1');
      expect(cache.get<String>('b'), isNull);
      expect(cache.get<String>('c'), '3');

      cache.put<String>('ephemeral', 'x', const Duration(milliseconds: 20));
      await Future<void>.delayed(const Duration(milliseconds: 35));
      expect(cache.get<String>('ephemeral'), isNull);

      cache.invalidatePrefix('a');
      expect(cache.get<String>('a'), isNull);
    });
  });

  group('AppImage.computeBoundedCacheWidth', () {
    test(
        'always returns bounded finite physical width even for null or infinite layout widths',
        () {
      expect(
        AppImage.computeBoundedCacheWidth(
          explicitWidth: null,
          constrainedWidth: null,
          viewportWidth: 390,
          devicePixelRatio: 3.0,
        ),
        1080,
      );
      expect(
        AppImage.computeBoundedCacheWidth(
          explicitWidth: double.infinity,
          constrainedWidth: 320,
          viewportWidth: 1440,
          devicePixelRatio: 2.0,
        ),
        640,
      );
      expect(
        AppImage.computeBoundedCacheWidth(
          explicitWidth: 120,
          constrainedWidth: 400,
          viewportWidth: 1440,
          devicePixelRatio: 2.0,
        ),
        240,
      );
      expect(
        AppImage.computeBoundedCacheWidth(
          explicitWidth: 12,
          constrainedWidth: null,
          viewportWidth: 390,
          devicePixelRatio: 1.0,
        ),
        64,
      );
    });
  });

  group('IsolatedCountdownText TickerMode awareness', () {
    testWidgets(
      'pauses 1-second timer ticks while hidden via TickerMode(enabled: false)',
      (tester) async {
        var remaining = 90;
        var computeCalls = 0;

        Widget buildTree({required bool tickerEnabled}) {
          return MaterialApp(
            home: TickerMode(
              enabled: tickerEnabled,
              child: Scaffold(
                body: IsolatedCountdownText(
                  sourceKey: 'booking-1',
                  computeRemainingSeconds: () {
                    computeCalls++;
                    return remaining;
                  },
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildTree(tickerEnabled: true));
        expect(find.text('01:30'), findsOneWidget);

        remaining = 89;
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('01:29'), findsOneWidget);

        // Chuyển sang ẩn tab (TickerMode = false): đồng hồ phải dừng hoàn toàn
        await tester.pumpWidget(buildTree(tickerEnabled: false));
        final callsWhenHidden = computeCalls;
        remaining = 85;
        await tester.pump(const Duration(seconds: 4));
        expect(computeCalls, callsWhenHidden);

        // Hiện lại tab: đồng hồ lập tức đồng bộ về giá trị thực tế 85s (01:25)
        await tester.pumpWidget(buildTree(tickerEnabled: true));
        await tester.pump();
        expect(find.text('01:25'), findsOneWidget);
      },
    );
  });

  group('VillaRepositoryImpl shared availability & embedded rules caching', () {
    test(
      'batches 6 months into 1 availability request and serves getNightlyPrices from RAM without duplicate HTTP calls',
      () async {
        final today = BookingDate.todayVn();
        final day1 = BookingDate(year: today.year, month: today.month, day: 10);
        final day2 = BookingDate(year: today.year, month: today.month, day: 11);
        final day3 = BookingDate(year: today.year, month: today.month, day: 12);

        final adapter = _CountingHttpAdapter((options) async {
          if (options.path == '/api/listings/101/availability') {
            return _jsonBody({
              'success': true,
              'data': {
                'listingId': 101,
                'month': today.month,
                'year': today.year,
                'months': 6,
                'days': [
                  {
                    'date': day1.toIsoDate(),
                    'isAvailable': true,
                    'price': 4200000,
                  },
                  {
                    'date': day2.toIsoDate(),
                    'isAvailable': true,
                    'price': 5200000,
                  },
                  {
                    'date': day3.toIsoDate(),
                    'isAvailable': false,
                    'price': 5200000,
                  },
                ],
              },
            });
          }
          if (options.path == '/api/listings/101') {
            return _jsonBody({
              'success': true,
              'data': {
                'listingId': 101,
                'title': 'The Palm Ocean Villa',
                'basePrice': 4200000,
                'bedrooms': 4,
                'beds': 4,
                'bathrooms': 4,
                'maxGuests': 10,
                'checkInFrom': '14:00',
                'checkOutBefore': '12:00',
                'smokingAllowed': false,
                'petsAllowed': true,
                'partyAllowed': false,
                'quietHours': '22:00 - 07:00',
              },
            });
          }
          return _jsonBody({'success': true, 'data': <String, dynamic>{}});
        });

        final client = DioClient(
          secureStorage: SecureStorageService.withMemoryCache(
              storage: _CountingSecureStorage()),
          httpClientAdapter: adapter,
        );
        final repo = VillaRepositoryImpl(client);

        final villa = await repo.getVillaById('101');
        expect(villa, isNotNull);
        expect(villa!.rules, isNotNull);
        expect(villa.rules!.allowPets, isTrue);
        expect(villa.bookedDatesIso, contains(day3.toIsoDate()));

        // Chỉ phát sinh đúng 2 request HTTP: 1 detail + 1 availability gộp 6 tháng (0 request /rules thừa)
        expect(adapter.requests.length, 2);
        final availRequests = adapter.requests
            .where((r) => r.path == '/api/listings/101/availability')
            .toList();
        expect(availRequests.length, 1);
        expect(availRequests.first.queryParameters['months'], 6);
        expect(
          adapter.requests.where((r) => r.path.endsWith('/rules')),
          isEmpty,
        );

        // Gọi getNightlyPrices cùng tháng: đọc 100% từ RAM cache (0 request HTTP bổ sung)
        final prices = await repo.getNightlyPrices(
          villaId: '101',
          checkIn: day1,
          checkOut: day3,
        );
        expect(prices.length, 2);
        expect(prices[0].priceVnd, 4200000);
        expect(prices[1].priceVnd, 5200000);
        expect(adapter.requests.length, 2);

        // Gọi lại getVillaById trong cửa sổ TTL: 0 request HTTP bổ sung
        final cachedVilla = await repo.getVillaById('101');
        expect(cachedVilla?.id, '101');
        expect(adapter.requests.length, 2);
      },
    );
  });
}
