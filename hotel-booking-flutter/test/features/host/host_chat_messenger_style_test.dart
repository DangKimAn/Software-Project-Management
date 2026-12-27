import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:hotel_booking_flutter/features/host/data/host_repository.dart';
import 'package:hotel_booking_flutter/features/host/presentation/screens/host_portal_screens.dart';

class _FakeDioClient {
  final Dio dio = Dio(BaseOptions(baseUrl: 'http://localhost:4000'));
}

class _ChatRecordingAdapter implements HttpClientAdapter {
  final ResponseBody Function(RequestOptions options) responder;

  _ChatRecordingAdapter({required this.responder});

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
  testWidgets(
    'Host chat displays Messenger-style bubbles (no sender name, hidden timestamp until drag or toggle)',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _FakeDioClient();
      client.dio.httpClientAdapter = _ChatRecordingAdapter(
        responder: (options) {
          if (options.path == '/api/conversations') {
            return _jsonResponse({
              'items': [
                {
                  'id': 'conv-101',
                  'conversationId': 'conv-101',
                  'listingTitle': 'The Palm Villa',
                  'guestName': 'ĐẶNG KIM AN',
                  'otherParticipant': {
                    'fullName': 'ĐẶNG KIM AN',
                  },
                  'lastMessage': {
                    'body': 'xin chao',
                    'createdAt': '2026-10-31T18:26:00.000Z',
                  },
                },
              ],
            });
          }
          if (options.path.contains('/api/conversations/conv-101/messages')) {
            return _jsonResponse({
              'items': [
                {
                  'messageId': 'm1',
                  'content': 'xin chao',
                  'senderRole': 'guest',
                  'senderName': 'ĐẶNG KIM AN',
                  'isMe': false,
                  'createdAt': '2026-10-31T18:26:00.000Z',
                },
                {
                  'messageId': 'm2',
                  'content': 'xin chao, ban can ho tro gi nhi',
                  'senderRole': 'host',
                  'senderName': 'The Palm Villa',
                  'isMe': true,
                  'createdAt': '2026-10-31T18:27:00.000Z',
                },
              ],
            });
          }
          return _jsonResponse({'items': <dynamic>[]});
        },
      );

      final repo = HostRepository(
        client as dynamic,
        roleResolver: () => 'host',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hostRepositoryProvider.overrideWithValue(repo),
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

      // Tap on conversation item to enter chat detail view
      expect(find.text('ĐẶNG KIM AN'), findsWidgets);
      await tester.tap(find.text('ĐẶNG KIM AN').first);
      await tester.pumpAndSettle();

      // 1. Verify messages content exists
      expect(find.text('xin chao'), findsOneWidget);
      expect(find.text('xin chao, ban can ho tro gi nhi'), findsOneWidget);

      // 2. Sender name should NOT be rendered above each message bubble (Messenger style)
      // The header title has "ĐẶNG KIM AN" exactly once, NOT duplicated above the bubble
      expect(find.text('ĐẶNG KIM AN'), findsOneWidget);

      // 3. Circular participant avatar ('Đ') appears in chat header and on the left of the guest message
      expect(find.text('Đ'), findsNWidgets(2));

      // 4. Local timestamps (converted from UTC via .toLocal()) should initially NOT be visible (progress = 0)
      final expectedTime1 = DateFormat('HH:mm')
          .format(DateTime.parse('2026-10-31T18:26:00.000Z').toLocal());
      final expectedTime2 = DateFormat('HH:mm')
          .format(DateTime.parse('2026-10-31T18:27:00.000Z').toLocal());
      expect(find.text(expectedTime1), findsNothing);
      expect(find.text(expectedTime2), findsNothing);

      // 5. Tap the clock toggle button to reveal timestamps
      final toggleBtn =
          find.byKey(const Key('host_chat_toggle_timestamps_btn'));
      expect(toggleBtn, findsOneWidget);
      await tester.tap(toggleBtn);
      await tester.pumpAndSettle();

      // All timestamps in the conversation are now revealed simultaneously in local time
      expect(find.text(expectedTime1), findsOneWidget);
      expect(find.text(expectedTime2), findsOneWidget);

      // 6. Tap again to hide timestamps
      await tester.tap(toggleBtn);
      await tester.pumpAndSettle();
      expect(find.text(expectedTime1), findsNothing);
      expect(find.text(expectedTime2), findsNothing);

      // 7. Long press (đè vào tin nhắn) to reveal 6 basic reaction icons
      await tester.longPress(find.text('xin chao'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reaction_heart_m1')), findsOneWidget);
      expect(find.byKey(const Key('reaction_laugh_m1')), findsOneWidget);
      expect(find.byKey(const Key('reaction_surprised_m1')), findsOneWidget);
      expect(find.byKey(const Key('reaction_sad_m1')), findsOneWidget);
      expect(find.byKey(const Key('reaction_angry_m1')), findsOneWidget);
      expect(find.byKey(const Key('reaction_like_m1')), findsOneWidget);

      // Tap heart icon to react
      await tester.tap(find.byKey(const Key('reaction_heart_m1')));
      await tester.pumpAndSettle();

      // Reaction badge icon is now attached to the bubble
      expect(find.byKey(const Key('reaction_badge_heart_m1')), findsOneWidget);

      // 8. Test quick reply chips filling input
      final quickChip = find.text('Dạ vâng, bên em đã nhận thông tin ạ!');
      expect(quickChip, findsOneWidget);
      await tester.tap(quickChip);
      await tester.pumpAndSettle();

      final inputFinder = find.byKey(const Key('host_message_input'));
      final inputWidget = tester.widget<TextField>(inputFinder);
      expect(
          inputWidget.controller?.text, 'Dạ vâng, bên em đã nhận thông tin ạ!');

      // When text is non-empty, send button appears
      expect(find.byKey(const Key('host_message_send_btn')), findsOneWidget);

      // 9. Verify Messenger toolbar buttons (Plus, Camera, Gallery, Mic, Quick LucideIcon)
      inputWidget.controller?.clear();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chat_more_features_btn')), findsOneWidget);
      expect(find.byKey(const Key('chat_camera_btn')), findsOneWidget);
      expect(find.byKey(const Key('chat_gallery_btn')), findsOneWidget);
      expect(find.byKey(const Key('chat_mic_btn')), findsOneWidget);
      expect(find.byKey(const Key('chat_input_smile_btn')), findsOneWidget);
      expect(find.byKey(const Key('chat_quick_emoji_btn')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('chat_quick_emoji_btn')),
          matching: find.byIcon(LucideIcons.thumbsUp),
        ),
        findsOneWidget,
      );
      expect(find.text('Nhắn tin'), findsOneWidget);
    },
  );

  testWidgets(
    'Host conversation list matches unified MessagesScreen layout (circular avatar, full name + dd/MM HH:mm, primary listing title, preview & hairline divider)',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _FakeDioClient();
      client.dio.httpClientAdapter = _ChatRecordingAdapter(
        responder: (options) {
          if (options.path == '/api/conversations') {
            return _jsonResponse({
              'items': [
                {
                  'id': 'conv-admin',
                  'conversationId': 'conv-admin',
                  'listingId': 12,
                  'listingTitle': 'Seaside Sunset Homestay & Studio Bãi Trước',
                  'otherParticipant': {
                    'fullName': 'Quản trị viên The Palm Villa',
                    'role': 'admin',
                  },
                  'lastMessage': {
                    'content': 'Hồ bơi của biệt thự là nước mặn hay nước ngọt?',
                    'createdAt': '2026-10-31T12:21:00.000Z',
                  },
                  'unreadCount': 0,
                },
                {
                  'id': 'conv-guest',
                  'conversationId': 'conv-guest',
                  'listingId': 12,
                  'listingTitle': 'Seaside Sunset Homestay & Studio Bãi Trước',
                  'guestName': 'ĐẶNG KIM AN',
                  'otherParticipant': {
                    'fullName': 'ĐẶNG KIM AN',
                    'role': 'guest',
                  },
                  'lastMessage': {
                    'content': '[Thích]',
                    'createdAt': '2026-10-31T11:49:00.000Z',
                  },
                  'unreadCount': 2,
                },
              ],
            });
          }
          return _jsonResponse({'items': <dynamic>[]});
        },
      );

      final repo = HostRepository(
        client as dynamic,
        roleResolver: () => 'host',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hostRepositoryProvider.overrideWithValue(repo),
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
      expect(tester.takeException(), isNull);

      // Full participant names without separate 'Quản trị viên' pill badge
      expect(find.text('Quản trị viên The Palm Villa'), findsOneWidget);
      expect(find.text('ĐẶNG KIM AN'), findsOneWidget);
      expect(find.text('Quản trị viên'), findsNothing);

      // Listing title rendered below participant name on both rows
      expect(
        find.text('Seaside Sunset Homestay & Studio Bãi Trước'),
        findsNWidgets(2),
      );

      // Message previews & unread count pill (only on unread conversation)
      expect(
        find.text('Hồ bơi của biệt thự là nước mặn hay nước ngọt?'),
        findsOneWidget,
      );
      expect(find.text('[Thích]'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    },
  );

  testWidgets(
    'Host chat replaces sync button with "Xem chỗ nghỉ" (Xem villa) button like guest interface',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _FakeDioClient();
      client.dio.httpClientAdapter = _ChatRecordingAdapter(
        responder: (options) {
          if (options.path == '/api/conversations') {
            return _jsonResponse({
              'items': [
                {
                  'id': 'conv-101',
                  'conversationId': 'conv-101',
                  'listingId': '101',
                  'listingTitle': 'The Palm Villa Vũng Tàu',
                  'guestName': 'Lê Hoàng Long',
                  'otherParticipant': {
                    'fullName': 'Lê Hoàng Long',
                  },
                },
              ],
            });
          }
          if (options.path.contains('/api/conversations/conv-101/messages')) {
            return _jsonResponse({
              'items': [
                {
                  'messageId': 'm1',
                  'content': 'What are the check-in and check-out times?',
                  'senderRole': 'guest',
                  'senderName': 'Lê Hoàng Long',
                  'isMe': false,
                  'createdAt': '2026-11-05T08:00:00.000Z',
                },
              ],
            });
          }
          return _jsonResponse({'items': <dynamic>[]});
        },
      );

      final repo = HostRepository(
        client as dynamic,
        roleResolver: () => 'host',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hostRepositoryProvider.overrideWithValue(repo),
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

      // Tap to open conversation detail
      await tester.tap(find.text('Lê Hoàng Long'));
      await tester.pumpAndSettle();

      // 1. Sync button (refreshCw) must NOT be present in chat header
      expect(find.byIcon(LucideIcons.refreshCw), findsNothing);

      // 2. "Xem villa" / "Xem chỗ nghỉ" button with externalLink icon must be present
      expect(find.byKey(const Key('view_listing_button')), findsOneWidget);
      expect(find.byIcon(LucideIcons.externalLink), findsOneWidget);
    },
  );
}
