import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotel_booking_flutter/features/host/data/host_repository.dart';
import 'package:hotel_booking_flutter/features/host/presentation/screens/host_portal_screens.dart';
import 'package:hotel_booking_flutter/features/host/presentation/widgets/host_sheet_sync_card.dart';
import 'package:hotel_booking_flutter/features/host/services/host_file_picker_service.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_header.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_semantic_icons.dart';

class _FakeAdapter implements HttpClientAdapter {
  final ResponseBody Function(RequestOptions options) responder;

  _FakeAdapter({required this.responder});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeFilePickerService implements HostFilePickerService {
  @override
  Future<HostPickedFile?> pickKycDocument({
    BuildContext? context,
    String title = '',
    bool imageOnly = false,
    HostKycFileSource source = HostKycFileSource.deviceFile,
  }) async =>
      null;

  @override
  Future<List<HostPickedFile>> pickListingImages({
    BuildContext? context,
    int maxImages = 30,
  }) async =>
      [];

  @override
  Future<HostPickedFile?> pickAvatarImage({BuildContext? context}) async =>
      null;

  @override
  Future<HostPickedFile> readFromFilePath(String filePath) async {
    return HostPickedFile(
      name: 'sample.png',
      bytes: Uint8List(0),
      sizeBytes: 0,
      mimeType: 'image/png',
    );
  }
}

ResponseBody _jsonResponse(dynamic data, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  group('Host Desktop Bento Grid Overview Widget Tests', () {
    late HostRepository repo;
    late _FakeFilePickerService fakePicker;

    setUp(() {
      final messagesByConv = <String, List<Map<String, dynamic>>>{
        'conv_101': [
          {
            'messageId': 'msg_101_1',
            'content': 'Tôi muốn nhận phòng sớm lúc 12h...',
            'senderRole': 'guest',
            'isMe': false,
            'createdAt': '2026-11-26T08:00:00.000Z',
          },
        ],
        'conv_102': [
          {
            'messageId': 'msg_102_1',
            'content': 'Cho mình xin vị trí đỗ xe 16 chỗ nhé',
            'senderRole': 'guest',
            'isMe': false,
            'createdAt': '2026-11-26T09:00:00.000Z',
          },
        ],
      };
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter(
          responder: (options) {
            if (options.path == '/api/host/listings/mine') {
              return _jsonResponse({
                'items': [
                  {
                    'listingId': 1,
                    'title': 'Palm Riverside Villa',
                    'status': 'published',
                    'basePrice': 3800000,
                    'bedrooms': 4,
                    'bathrooms': 4,
                    'maxGuests': 10,
                    'ward': 'Phường Thắng Tam',
                    'city': 'Vũng Tàu',
                  },
                  {
                    'listingId': 2,
                    'title': 'Studio Biển Palm Oasis',
                    'status': 'published',
                    'basePrice': 1250000,
                    'bedrooms': 1,
                    'bathrooms': 1,
                    'maxGuests': 2,
                    'ward': 'Phường 2',
                    'city': 'Vũng Tàu',
                  },
                ],
              });
            }
            if (options.path == '/api/host/bookings') {
              return _jsonResponse({
                'items': [
                  {
                    'bookingId': 101,
                    'bookingCode': 'PLM-101',
                    'listingId': 1,
                    'listingTitle': 'Palm Riverside Villa',
                    'guestName': 'Lê Hoàng Long',
                    'checkInDate': '2026-11-26',
                    'checkOutDate': '2026-11-28',
                    'nights': 2,
                    'guestsCount': 8,
                    'totalPrice': 7600000,
                    'status': 'confirmed',
                    'paymentStatus': 'paid',
                  },
                ],
              });
            }
            if (options.path == '/api/conversations') {
              return _jsonResponse({
                'items': [
                  {
                    'conversationId': 'conv_101',
                    'guestName': 'Lê Hoàng Long',
                    'bookingId': 101,
                    'bookingCode': '#PLM-101',
                    'listingTitle': 'Palm Riverside Villa',
                    'lastMessageContent': 'Tôi muốn nhận phòng sớm lúc 12h...',
                    'unreadCount': 1,
                  },
                  {
                    'conversationId': 'conv_102',
                    'guestName': 'Nguyễn Thu Hà',
                    'bookingId': 101,
                    'bookingCode': '#PLM-101',
                    'listingTitle': 'Palm Riverside Villa',
                    'lastMessageContent':
                        'Cho mình xin vị trí đỗ xe 16 chỗ nhé',
                    'unreadCount': 2,
                  },
                ],
              });
            }
            if (options.path.startsWith('/api/conversations/') &&
                options.path.endsWith('/messages')) {
              final segments = options.path.split('/');
              final convId = segments.length >= 4 ? segments[3] : 'conv_101';
              final list = messagesByConv.putIfAbsent(convId, () => []);
              if (options.method == 'POST') {
                final body = options.data is Map
                    ? Map<String, dynamic>.from(options.data as Map)
                    : <String, dynamic>{};
                final created = {
                  'messageId': 'msg_${list.length + 1}',
                  'content': body['content'] ?? body['body'] ?? '',
                  'senderRole': 'host',
                  'isMe': true,
                  'createdAt': '2026-11-26T10:00:00.000Z',
                };
                list.add(created);
                return _jsonResponse(created);
              }
              return _jsonResponse({'items': list});
            }
            if (options.path == '/api/host/payout-accounts') {
              return _jsonResponse({'items': <dynamic>[]});
            }
            if (options.path == '/api/host/reports/revenue') {
              return _jsonResponse({
                'totals': {
                  'grossRevenue': 76000000,
                  'hostRevenue': 68880000,
                  'bookingCount': 1,
                },
              });
            }
            return _jsonResponse({'items': <dynamic>[]});
          },
        );
      repo = HostRepository(dio, roleResolver: () => 'host');
      fakePicker = _FakeFilePickerService();
    });

    testWidgets(
      'Desktop (1440x900): renders Palm Villa Bento Overview with #ECF5F4 container, hero villa, KPIs, 3 bottom cards, no toggle',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hostRepositoryProvider.overrideWithValue(repo),
              hostFilePickerProvider.overrideWithValue(fakePicker),
              hostCurrentUserRoleProvider.overrideWithValue('host'),
            ],
            child: const MaterialApp(
              home: HostPortalScreen(
                initialSection: HostPortalSection.overview,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Brand Logo
        expect(find.text('The Palm Villa'), findsOneWidget);
        expect(find.byType(AppBrandIcon), findsOneWidget);

        // 2. Navigation pill tabs (Full suite)
        expect(find.byKey(const Key('host_sidebar_overview')), findsOneWidget);
        expect(
            find.byKey(const Key('host_sidebar_properties')), findsOneWidget);
        expect(find.byKey(const Key('host_sidebar_bookings')), findsOneWidget);
        expect(find.byKey(const Key('host_sidebar_calendar')), findsOneWidget);
        expect(find.byKey(const Key('host_sidebar_reports')), findsOneWidget);
        expect(find.byKey(const Key('host_sidebar_reviews')), findsOneWidget);
        expect(find.byKey(const Key('host_sidebar_guests')), findsOneWidget);
        expect(find.byKey(const Key('host_sidebar_settings')), findsOneWidget);
        expect(find.byKey(const Key('host_sidebar_support')), findsOneWidget);

        // Header Action buttons
        expect(
            find.byKey(const Key('host_bento_messages_btn')), findsOneWidget);
        expect(find.byKey(const Key('host_bento_profile_menu_btn')),
            findsOneWidget);

        // 3. Sub-bar: Realtime Vietnamese date & Interactive Search & Red Button + Thêm chỗ nghỉ
        expect(find.textContaining('Tháng'), findsOneWidget);
        expect(
            find.byKey(const Key('host_bento_search_input')), findsOneWidget);
        expect(find.byKey(const Key('host_bento_add_property_btn')),
            findsOneWidget);
        expect(find.text('+ Thêm chỗ nghỉ'), findsOneWidget);

        // Test search input interaction
        await tester.enterText(
            find.byKey(const Key('host_bento_search_input')), 'Villa biển');
        await tester.pump();
        expect(find.text('Villa biển'), findsOneWidget);

        // 4. Verify ZERO role toggle exists
        expect(find.text('Chủ nhà'), findsNothing);
        expect(find.text('Khách thuê'), findsNothing);

        // 5. Left KPI Column (real computed data, zero hardcoded mock numbers)
        expect(find.text('ĐƠN BÁN TUẦN NÀY'), findsOneWidget);
        expect(find.text('TỈ LỆ LẤP PHÒNG'), findsOneWidget);
        expect(find.text('78.5%'), findsNothing);
        expect(find.text('Đơn hoàn tất'), findsOneWidget);
        expect(find.text('Doanh thu tổng'), findsOneWidget);
        expect(find.textContaining('68.880.000'), findsOneWidget);

        // 6. Hero Villa image asset
        final heroImageFinder = find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is AssetImage &&
              (widget.image as AssetImage).assetName ==
                  'assets/images/host_bento_hero_villa.png',
        );
        expect(heroImageFinder, findsOneWidget);

        // 7. Bottom 3 Flat Cards (real API-backed metrics and conversations)
        // Card 1: Revenue & Growth bar chart
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data == 'Chưa có dữ liệu' ||
                    (w.data?.startsWith('Đỉnh ') ?? false)),
          ),
          findsWidgets,
        );
        expect(find.text('Phân tích doanh thu & Tăng trưởng tuần'),
            findsOneWidget);
        expect(
          find.text(
              'Theo dõi nhịp lưu trú, tối ưu hóa giá cuối tuần để đạt tỷ lệ lấp đầy tối đa.'),
          findsOneWidget,
        );

        // Card 2: Business Efficiency (real revenue/nights/conversion rate)
        expect(find.text('Hiệu quả kinh doanh'), findsOneWidget);
        expect(find.text('Lợi nhuận ròng'), findsOneWidget);
        expect(find.text('Tổng đêm lưu trú'), findsOneWidget);
        expect(find.text('Tỉ lệ chốt đơn'), findsOneWidget);
        expect(find.text('52.4Tr'), findsNothing);
        expect(find.text('2.45K'), findsNothing);

        // Card 3: Guest Messages (from real /api/conversations)
        expect(find.text('Tin nhắn khách'), findsOneWidget);
        expect(find.text('Lê Hoàng Long'), findsOneWidget);
        expect(find.text('Nguyễn Thu Hà'), findsOneWidget);
        expect(find.text('Đặng Kim An'), findsNothing);
        expect(find.text('Trần Minh Quân'), findsNothing);

        // 8. Right Aside Listing Column (from real /api/host/listings/mine)
        expect(find.text('Danh sách chỗ nghỉ'), findsOneWidget);
        expect(find.text('Mới đăng ⌄'), findsOneWidget);
        expect(find.text('Palm Riverside Villa'), findsOneWidget);
        expect(find.text('Studio Biển Palm Oasis'), findsOneWidget);
        expect(find.textContaining('3.800.000'), findsOneWidget);
        expect(find.textContaining('1.250.000'), findsOneWidget);

        // 9. Synchronized Home, Logout, and NotificationBell exist
        expect(find.byType(NotificationBell), findsOneWidget);
        expect(find.byKey(const Key('host_portal_home_btn')), findsOneWidget);
        expect(find.byKey(const Key('host_portal_logout_btn')), findsOneWidget);
      },
    );

    testWidgets(
      'Mobile (360x800): renders Mobile overview cleanly without desktop bento components',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hostRepositoryProvider.overrideWithValue(repo),
              hostFilePickerProvider.overrideWithValue(fakePicker),
              hostCurrentUserRoleProvider.overrideWithValue('host'),
            ],
            child: const MaterialApp(
              home: HostPortalScreen(
                initialSection: HostPortalSection.overview,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // On mobile: Desktop bento subbar and add property button should NOT be rendered
        expect(
            find.byKey(const Key('host_bento_add_property_btn')), findsNothing);
        expect(find.text('The Palm Villa'), findsNothing);
      },
    );

    testWidgets(
      'Desktop Properties (1440x900): renders real villa images and clicking Chỉnh sửa opens edit form',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hostRepositoryProvider.overrideWithValue(repo),
              hostFilePickerProvider.overrideWithValue(fakePicker),
              hostCurrentUserRoleProvider.overrideWithValue('host'),
            ],
            child: const MaterialApp(
              home: HostPortalScreen(
                initialSection: HostPortalSection.properties,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Check that villa cards are rendered
        expect(find.text('Palm Riverside Villa'), findsOneWidget);
        expect(find.text('Studio Biển Palm Oasis'), findsOneWidget);

        // Check that Chỉnh sửa buttons exist
        final editBtn1 = find.byKey(const Key('bento_listing_edit_btn_1'));
        expect(editBtn1, findsOneWidget);

        // Click Chỉnh sửa on listing 1
        await tester.tap(editBtn1);
        await tester.pumpAndSettle();

        // Verify that the edit form is loaded with listing 1
        expect(find.text('Chỉnh sửa chỗ nghỉ #1'), findsOneWidget);
        expect(find.byKey(const Key('bento_new_property_back_btn')),
            findsOneWidget);
      },
    );

    testWidgets(
      'Desktop Bookings (1440x900): clicking Chi tiết opens booking detail dialog',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hostRepositoryProvider.overrideWithValue(repo),
              hostFilePickerProvider.overrideWithValue(fakePicker),
              hostCurrentUserRoleProvider.overrideWithValue('host'),
            ],
            child: const MaterialApp(
              home: HostPortalScreen(
                initialSection: HostPortalSection.bookings,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final detailBtn = find.byKey(const Key('bento_booking_detail_btn_101'));
        expect(detailBtn, findsOneWidget);

        await tester.tap(detailBtn);
        await tester.pumpAndSettle();

        expect(find.text('Chi tiết đơn đặt phòng #PLM-101'), findsOneWidget);
        expect(find.text('Tổng thanh toán'), findsOneWidget);

        await tester
            .tap(find.byKey(const Key('bento_booking_detail_close_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Chi tiết đơn đặt phòng #PLM-101'), findsNothing);
      },
    );

    testWidgets(
      'Desktop Calendar (1440x900): renders 2-column SheetSync + unified villa accordion + mobile-style calendar',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hostRepositoryProvider.overrideWithValue(repo),
              hostFilePickerProvider.overrideWithValue(fakePicker),
              hostCurrentUserRoleProvider.overrideWithValue('host'),
            ],
            child: const MaterialApp(
              home: HostPortalScreen(
                initialSection: HostPortalSection.calendar,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Left column has HostSheetSyncCard & unified 1-villa selector
        expect(find.byType(HostSheetSyncCard), findsOneWidget);
        expect(find.text('Chỗ nghỉ đang chọn'), findsOneWidget);
        expect(
          find.byKey(const Key('bento_calendar_selected_villa')),
          findsOneWidget,
        );
        // Dropdown is closed by default so option 2 is not visible yet
        expect(
          find.byKey(const Key('bento_calendar_option_villa_2')),
          findsNothing,
        );

        // 2. Right column uses full "Tháng M YYYY" and omits old header/KPI strip
        final now = DateTime.now();
        expect(find.text('Tháng ${now.month} ${now.year}'), findsOneWidget);
        expect(find.text('Lịch lưu trú & Giá theo ngày'), findsNothing);

        // 3. Expand seamless villa accordion and verify option 2 + per-villa Xem chi tiết
        await tester
            .tap(find.byKey(const Key('bento_calendar_selected_villa')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('bento_calendar_option_villa_2')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('bento_calendar_villa_detail_btn_1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('bento_calendar_villa_detail_btn_2')),
          findsOneWidget,
        );

        // 4. Tap "Xem chi tiết" on villa 2 jumps to Properties tab
        await tester
            .tap(find.byKey(const Key('bento_calendar_villa_detail_btn_2')));
        await tester.pumpAndSettle();
        expect(find.text('TỔNG CHỖ NGHỈ'), findsOneWidget);
      },
    );

    testWidgets(
      'Desktop Bookings (1440x900): pins top header/KPI/filters and scrolls table when many bookings exist',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final manyBookings = List.generate(
          25,
          (i) => {
            'bookingId': i + 1,
            'guestName': 'Khách số ${i + 1}',
            'listingTitle': 'Palm Villa #${i + 1}',
            'checkInDate': '2026-11-01',
            'checkOutDate': '2026-11-03',
            'totalPrice': 3000000,
            'status': 'confirmed',
            'paymentStatus': 'paid',
          },
        );

        final manyDio = Dio()
          ..httpClientAdapter = _FakeAdapter(
            responder: (options) {
              if (options.path == '/api/host/listings/mine') {
                return _jsonResponse({'items': <dynamic>[]});
              }
              if (options.path == '/api/host/bookings') {
                return _jsonResponse({'items': manyBookings});
              }
              return _jsonResponse({'data': <String, dynamic>{}});
            },
          );
        final manyRepo = HostRepository(manyDio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hostRepositoryProvider.overrideWithValue(manyRepo),
              hostFilePickerProvider.overrideWithValue(fakePicker),
              hostCurrentUserRoleProvider.overrideWithValue('host'),
            ],
            child: const MaterialApp(
              home: HostPortalScreen(
                initialSection: HostPortalSection.bookings,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final topBarFinder = find.text('The Palm Villa');
        final kpiFinder = find.text('TỔNG ĐƠN ĐẶT PHÒNG');
        final tableHeaderFinder = find.text('MÃ ĐƠN');
        final tableScrollFinder =
            find.byKey(const Key('bento_bookings_table_scroll'));

        expect(topBarFinder, findsOneWidget);
        expect(kpiFinder, findsOneWidget);
        expect(tableHeaderFinder, findsOneWidget);
        expect(tableScrollFinder, findsOneWidget);

        final initialTopBarY = tester.getTopLeft(topBarFinder).dy;
        final initialKpiY = tester.getTopLeft(kpiFinder).dy;
        final initialTableHeaderY = tester.getTopLeft(tableHeaderFinder).dy;

        // #PLM-25 is at the top (sorted descending); #PLM-1 is at the bottom
        expect(find.text('#PLM-25'), findsOneWidget);
        expect(find.text('#PLM-1'), findsNothing);

        await tester.scrollUntilVisible(
          find.text('#PLM-1'),
          300,
          scrollable: find.descendant(
            of: tableScrollFinder,
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('#PLM-1'), findsOneWidget);
        expect(tester.getTopLeft(topBarFinder).dy, initialTopBarY);
        expect(tester.getTopLeft(kpiFinder).dy, initialKpiY);
        expect(tester.getTopLeft(tableHeaderFinder).dy, initialTableHeaderY);
      },
    );

    testWidgets(
      'Desktop Messages (1440x900): fills height with 40px 3-side margins and supports switching, sending, and Xem đơn',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hostRepositoryProvider.overrideWithValue(repo),
              hostFilePickerProvider.overrideWithValue(fakePicker),
              hostCurrentUserRoleProvider.overrideWithValue('host'),
            ],
            child: const MaterialApp(
              home: HostPortalScreen(
                initialSection: HostPortalSection.messages,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final cardFinder = find.byKey(const Key('bento_messages_card'));
        expect(cardFinder, findsOneWidget);
        final cardRect = tester.getRect(cardFinder);
        expect(cardRect.left, 40);
        expect(1440 - cardRect.right, 40);
        expect(900 - cardRect.bottom, 40);
        expect(cardRect.height, greaterThan(650));

        // Switch conversation to Nguyễn Thu Hà (real conversation conv_102)
        await tester.tap(find.byKey(const Key('bento_conv_item_conv_102')));
        await tester.pumpAndSettle();
        expect(
            find.text('Đơn #PLM-101 • Palm Riverside Villa'), findsOneWidget);

        // Enter and send a message
        await tester.enterText(
          find.byKey(const Key('bento_chat_input_field')),
          'Bãi đỗ xe ở cổng số 2 nhé bạn',
        );
        await tester.tap(find.byKey(const Key('bento_chat_send_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Bãi đỗ xe ở cổng số 2 nhé bạn'), findsWidgets);

        // Open Xem đơn dialog (linked to real booking #PLM-101)
        await tester.tap(find.byKey(const Key('bento_chat_view_order_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Chi tiết đơn đặt phòng #PLM-101'), findsOneWidget);

        await tester
            .tap(find.byKey(const Key('bento_booking_detail_close_btn')));
        await tester.pumpAndSettle();
      },
    );
  });
}
