// CONFLICT-RESOLVED: Chuẩn hóa tên tệp kiểm thử từ tiếng Việt không dấu sang tiếng Anh quốc tế (host_listing_stepper_wizard_test.dart).
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotel_booking_flutter/core/network/dio_client.dart';
import 'package:hotel_booking_flutter/features/host/data/host_repository.dart';
import 'package:hotel_booking_flutter/features/host/presentation/screens/host_listing_form_screen.dart';
import 'package:hotel_booking_flutter/features/host/services/host_file_picker_service.dart';

class FakeTestFilePickerService implements HostFilePickerService {
  HostPickedFile? nextKycFile;
  List<HostPickedFile> nextListingImages = [];

  @override
  Future<HostPickedFile?> pickKycDocument({
    BuildContext? context,
    String title = '',
    // CONFLICT-RESOLVED: Đáp ứng chữ ký `pickKycDocument` hợp nhất gồm cả `imageOnly` và `source`.
    bool imageOnly = false,
    HostKycFileSource source = HostKycFileSource.deviceFile,
  }) async =>
      nextKycFile;

  @override
  Future<List<HostPickedFile>> pickListingImages({
    BuildContext? context,
    int maxImages = 30,
  }) async =>
      nextListingImages;

  @override
  Future<HostPickedFile?> pickAvatarImage({BuildContext? context}) async =>
      nextKycFile;

  @override
  Future<HostPickedFile> readFromFilePath(String filePath) async {
    return HostPickedFile(
      bytes: Uint8List.fromList([1, 2, 3]),
      name: 'test.jpg',
      sizeBytes: 3,
      mimeType: 'image/jpeg',
    );
  }
}

class FakeRecordingHttpClientAdapter implements HttpClientAdapter {
  final ResponseBody Function(RequestOptions options) responder;
  final List<RequestOptions> requests = [];

  FakeRecordingHttpClientAdapter({required this.responder});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonResponse(dynamic data, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'HostListingFormScreen Step-by-Step Wizard navigates steps, reviews summary, and shows success dialog',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final apiAdapter = FakeRecordingHttpClientAdapter(
      responder: (options) {
        if (options.path == '/api/amenities') {
          return jsonResponse({
            'items': [
              {'amenityId': 1, 'name': 'Wifi tốc độ cao', 'category': 'Cơ bản'},
              {'amenityId': 2, 'name': 'Hồ bơi riêng', 'category': 'Tiện ích'},
            ],
          });
        }
        if (options.method == 'POST' && options.path == '/api/host/listings') {
          return jsonResponse({
            'listingId': 105,
            ...Map<String, dynamic>.from(options.data as Map),
          }, statusCode: 201);
        }
        if (options.path == '/api/host/listings/105/amenities') {
          return jsonResponse({'amenityIds': <int>[]});
        }
        if (options.path == '/api/host/listings/105/rules') {
          return jsonResponse({'ok': true});
        }
        return jsonResponse(<String, dynamic>{});
      },
    );

    final client = DioClient()..dio.httpClientAdapter = apiAdapter;
    final repo = HostRepository(client);
    final fakePicker = FakeTestFilePickerService();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostRepositoryProvider.overrideWithValue(repo),
          hostFilePickerProvider.overrideWithValue(fakePicker),
          hostCurrentUserRoleProvider.overrideWithValue('host'),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: HostListingFormScreen(
              embedded: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Kiểm tra xuất hiện thanh tiến trình tối giản với Độ hoàn thiện
    expect(find.text('Độ hoàn thiện'), findsOneWidget);
    expect(find.text('Thông tin cơ bản'), findsWidgets);

    // 2. Điền thông tin Bước 1 (Tên & Mô tả)
    await tester.enterText(
      find.byKey(const Key('listing_title_input')),
      'The Palm Luxury Ocean Villa',
    );
    await tester.enterText(
      find.byKey(const Key('listing_description_input')),
      'Biệt thự nghỉ dưỡng view biển tuyệt đẹp tại Bãi Sau Vũng Tàu.',
    );
    await tester.pumpAndSettle();

    Future<void> tapNext() async {
      final btn = find.text('Tiếp tục');
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn);
      await tester.pumpAndSettle();
    }

    // 3. Nhấn Tiếp tục -> Chuyển sang Bước 2 (Vị trí)
    await tapNext();
    expect(find.text('Vị trí'), findsWidgets);

    // 4. Nhập địa chỉ Bước 2
    await tester.enterText(
      find.byKey(const Key('listing_address_input')),
      '120 Hạ Long, Phường 2',
    );
    await tester.pumpAndSettle();

    // 5. Nhấn Tiếp tục qua các bước cho đến bước cuối cùng (Xem lại & Xác nhận)
    // Bước 2 -> 3 (Giá & Phòng)
    await tapNext();
    // Bước 3 -> 4 (Nội quy & Chính sách)
    await tapNext();
    // Bước 4 -> 5 (Tiện nghi & Dịch vụ)
    await tapNext();
    // Bước 5 -> 6 (Hình ảnh)
    await tapNext();
    // Bước 6 -> 7 (Kiểm tra & Xác nhận thông tin)
    await tapNext();

    // Kiểm tra đã ở Bước 7: Xem lại thông tin
    expect(find.text('Kiểm tra & Xác nhận thông tin'), findsOneWidget);
    expect(find.text('The Palm Luxury Ocean Villa'), findsWidgets);
    expect(find.textContaining('120 Hạ Long'), findsOneWidget);

    // 6. Nhấn nút "Lưu chỗ nghỉ" (listing_save_btn)
    final saveBtn = find.byKey(const Key('listing_save_btn'));
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    // 7. Kiểm tra xuất hiện Dialog Lưu thành công đẹp mắt
    expect(find.text('Thêm chỗ nghỉ thành công!'), findsOneWidget);
    expect(find.text('Quản lý danh sách chỗ nghỉ'), findsOneWidget);
    expect(find.text('Thêm tiếp chỗ nghỉ khác'), findsOneWidget);
  });

  testWidgets(
      'HostListingFormScreen embedded on compact mobile viewport scrolls via drag to reveal Tiếp tục button',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final apiAdapter = FakeRecordingHttpClientAdapter(
      responder: (options) {
        if (options.path == '/api/amenities') {
          return jsonResponse({'items': const <Map<String, dynamic>>[]});
        }
        return jsonResponse(<String, dynamic>{});
      },
    );

    final client = DioClient()..dio.httpClientAdapter = apiAdapter;
    final repo = HostRepository(client);
    final fakePicker = FakeTestFilePickerService();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostRepositoryProvider.overrideWithValue(repo),
          hostFilePickerProvider.overrideWithValue(fakePicker),
          hostCurrentUserRoleProvider.overrideWithValue('host'),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SizedBox(height: 64),
                Expanded(
                  child: HostListingFormScreen(
                    embedded: true,
                  ),
                ),
                SizedBox(height: 74),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final nextButton = find.text('Tiếp tục');
    final initialBottom = tester.getBottomLeft(nextButton).dy;
    const viewportBottom = 680 - 74;
    expect(initialBottom, greaterThan(viewportBottom));

    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();

    final afterDragBottom = tester.getBottomLeft(nextButton).dy;
    expect(afterDragBottom, lessThanOrEqualTo(viewportBottom));
  });
}
