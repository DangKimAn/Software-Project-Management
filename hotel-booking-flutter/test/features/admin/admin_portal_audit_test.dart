import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotel_booking_flutter/features/admin/data/admin_repository.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/screens/admin_portal_screens.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/theme/admin_studio_tokens.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/widgets/admin_studio_widgets.dart';
import 'package:hotel_booking_flutter/features/auth/domain/entities/auth_session.dart';
import 'package:hotel_booking_flutter/features/auth/domain/entities/user.dart';
import 'package:hotel_booking_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:hotel_booking_flutter/features/auth/presentation/view_models/auth_notifier.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_image.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_semantic_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

typedef _AdapterHandler = ResponseBody Function(RequestOptions options);

class _MockDioAdapter implements HttpClientAdapter {
  _MockDioAdapter(this._handler);

  final _AdapterHandler _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(
  Object body, {
  int statusCode = 200,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

class _StubAuthRepository implements AuthRepository {
  _StubAuthRepository(this._user);

  final User? _user;

  @override
  Future<User?> getCurrentUser() async => _user;

  @override
  Future<AuthSession> login({
    required String identifier,
    required String password,
  }) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> loginWithGoogle({required String idToken}) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> register({
    required String email,
    required String password,
    required String firstName,
    required String lastName,
    String? phone,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> forgotPassword({required String identifier}) async {}

  @override
  Future<void> resetPassword({
    required String identifier,
    required String otp,
    required String newPassword,
  }) async {}

  @override
  Future<User> updateProfile({
    String? fullName,
    String? phone,
    String? bio,
    String? location,
    String? job,
    String? dreamDestination,
    String? school,
    List<String>? languages,
    String? avatarUrl,
  }) =>
      throw UnimplementedError();

  @override
  Future<User> updateAvatar({required String url, String? key}) =>
      throw UnimplementedError();

  @override
  Future<void> logout() async {}
}

Widget _buildTestPortal({
  required String activeTab,
  required AdminRepository repository,
  User? actor,
  Size surfaceSize = const Size(1280, 900),
  double textScale = 1.0,
}) {
  const defaultAdminActor = User(
    id: '999',
    email: 'admin@palm.vn',
    firstName: 'Admin',
    lastName: 'System',
    role: 'admin',
    roles: ['admin'],
  );
  final authRepo = _StubAuthRepository(actor ?? defaultAdminActor);
  return ProviderScope(
    overrides: [
      adminRepositoryProvider.overrideWithValue(repository),
      authRepositoryProvider.overrideWithValue(authRepo),
      authNotifierProvider.overrideWith((ref) => AuthNotifier(authRepo)),
    ],
    child: MediaQuery(
      data: MediaQueryData(
        size: surfaceSize,
        textScaler: TextScaler.linear(textScale),
      ),
      child: MaterialApp(
        home: AdminPortalScreen(activeTab: activeTab),
      ),
    ),
  );
}

void main() {
  group('AdminRepository — Error classification, KYC masking & pagination', () {
    test(
      'distinguishes offline network error from HTTP 500/403/409/422 and redacts sensitive tokens',
      () {
        final req = RequestOptions(path: '/api/admin/reports/revenue');

        final offlineErr = DioException(
          requestOptions: req,
          type: DioExceptionType.connectionError,
          message: 'SocketException: Failed host lookup',
        );
        expect(AdminRepository.isOfflineError(offlineErr), isTrue);
        expect(
          AdminRepository.extractErrorMessage(offlineErr),
          contains('Không thể kết nối máy chủ'),
        );

        final server500 = DioException(
          requestOptions: req,
          type: DioExceptionType.badResponse,
          response: Response(
            requestOptions: req,
            statusCode: 500,
            data: {'message': 'Internal database failure'},
          ),
        );
        expect(AdminRepository.isOfflineError(server500), isFalse);
        expect(AdminRepository.extractStatusCode(server500), 500);
        expect(
          AdminRepository.extractErrorMessage(server500),
          'Internal database failure',
        );

        final conflict409 = DioException(
          requestOptions: req,
          type: DioExceptionType.badResponse,
          response: Response(
            requestOptions: req,
            statusCode: 409,
            data: {'message': 'Listing is not pending approval'},
          ),
        );
        expect(AdminRepository.isOfflineError(conflict409), isFalse);
        expect(AdminRepository.extractStatusCode(conflict409), 409);
        expect(
          AdminRepository.extractErrorMessage(conflict409),
          'Listing is not pending approval',
        );

        final validation422 = DioException(
          requestOptions: req,
          type: DioExceptionType.badResponse,
          response: Response(
            requestOptions: req,
            statusCode: 422,
            data: {
              'details': [
                {'message': 'Reason must not be empty'},
                {'msg': 'Invalid status transition'},
              ],
            },
          ),
        );
        expect(AdminRepository.extractStatusCode(validation422), 422);
        expect(
          AdminRepository.extractErrorMessage(validation422),
          'Reason must not be empty; Invalid status transition',
        );

        final leakedTokenError = DioException(
          requestOptions: req,
          type: DioExceptionType.badResponse,
          response: Response(
            requestOptions: req,
            statusCode: 400,
            data: {
              'message':
                  'Failed for Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.secret and https://r2.example.com/doc.jpg?X-Amz-Signature=abcdef123456',
            },
          ),
        );
        final sanitized = AdminRepository.extractErrorMessage(leakedTokenError);
        expect(
          sanitized,
          isNot(contains('eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9')),
        );
        expect(sanitized, isNot(contains('abcdef123456')));
        expect(sanitized, contains('[REDACTED]'));

        expect(AdminRepository.maskKycIdentifier('079099001234'), '***1234');
        expect(AdminRepository.maskKycIdentifier('***1234'), '***1234');
        expect(AdminRepository.maskKycIdentifier(''), '—');
      },
    );

    test(
      'supports paginated pending listings, host applications, and verifications',
      () async {
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) {
          if (options.path == '/api/admin/listings/pending') {
            return _jsonResponse({
              'success': true,
              'data': {
                'listings': [
                  {'listingId': '101', 'title': 'Villa A'},
                ],
                'pagination': {
                  'page': 2,
                  'limit': 10,
                  'total': 25,
                  'totalPages': 3,
                },
              },
            });
          }
          if (options.path == '/api/admin/host-applications') {
            return _jsonResponse({
              'success': true,
              'data': {
                'items': [
                  {'applicationId': '201', 'status': 'pending'},
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 42,
                  'totalPages': 3,
                },
              },
            });
          }
          if (options.path == '/api/admin/verifications') {
            return _jsonResponse({
              'success': true,
              'data': {
                'verifications': [
                  {'verificationId': '301', 'status': 'pending'},
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 1,
                  'totalPages': 1,
                },
              },
            });
          }
          return _jsonResponse({'data': <String, dynamic>{}});
        });

        final repo = AdminRepository(dio);
        final listingsPage =
            await repo.getPendingListingsPaginated(page: 2, limit: 10);
        expect(listingsPage.page, 2);
        expect(listingsPage.total, 25);
        expect(listingsPage.totalPages, 3);
        expect(listingsPage.items.single['listingId'], '101');

        final appsPage =
            await repo.getAdminHostApplicationsPaginated(page: 1, limit: 20);
        expect(appsPage.total, 42);
        expect(appsPage.totalPages, 3);

        final verificationsPage =
            await repo.getAdminVerificationsPaginated(page: 1, limit: 20);
        expect(verificationsPage.total, 1);
        expect(verificationsPage.items.single['verificationId'], '301');
      },
    );
  });

  group('1. Dashboard Overview Tab (tong-quan)', () {
    testWidgets(
      'supports 7/30/90 day filters, empty state, offline/server error and retry recovery',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        int callBatch = 0;
        final requestedGroups = <String>[];
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) {
          if (options.path == '/api/users') {
            callBatch += 1;
          }
          if (options.path == '/api/admin/reports/revenue') {
            requestedGroups.add('${options.queryParameters['group']}');
          }
          // First batch: simulate offline network error
          if (callBatch == 1) {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.connectionError,
              message: 'Network unreachable',
            );
          }
          // Second batch (after retry): return empty 0-activity report
          if (callBatch == 2) {
            return _jsonResponse({
              'success': true,
              'data': {
                'totals': {
                  'grossRevenue': 0,
                  'platformRevenue': 0,
                  'hostRevenue': 0,
                  'totalBookings': 0,
                  'activeListings': 0,
                  'listingsCreated': 0,
                  'totalHosts': 0,
                },
                'series': const <Map<String, dynamic>>[],
                'pagination': {'total': 0},
              },
            });
          }
          // Third batch (90 days filter): return populated report
          if (options.path == '/api/users') {
            return _jsonResponse({
              'data': {
                'users': const <Map<String, dynamic>>[],
                'pagination': {'total': 64},
              },
            });
          }
          if (options.path == '/api/admin/listings/pending') {
            return _jsonResponse({
              'data': {
                'listings': const <Map<String, dynamic>>[],
                'pagination': {'total': 5},
              },
            });
          }
          if (options.path == '/api/admin/reports/revenue') {
            return _jsonResponse({
              'data': {
                'totals': {
                  'grossRevenue': 45000000,
                  'platformRevenue': 6750000,
                  'hostRevenue': 38250000,
                  'pendingStayRevenue': 8300000,
                  'pendingStayHostRevenue': 7500000,
                  'pendingStayBookingCount': 1,
                },
                'series': [
                  {
                    'period': '2026-08',
                    'grossRevenue': 20000000,
                    'bookingCount': 4,
                  },
                  {
                    'period': '2026-09',
                    'grossRevenue': 25000000,
                    'bookingCount': 6,
                  },
                ],
              },
            });
          }
          if (options.path == '/api/admin/reports/bookings') {
            return _jsonResponse({
              'data': {
                'totals': {'totalBookings': 10},
              },
            });
          }
          if (options.path == '/api/admin/reports/listings') {
            return _jsonResponse({
              'data': {
                'totals': {'activeListings': 18, 'listingsCreated': 4},
              },
            });
          }
          if (options.path == '/api/admin/reports/hosts') {
            return _jsonResponse({
              'data': {
                'totals': {
                  'hostsCreated': 3,
                  'activeHosts': 12,
                  'verifiedHosts': 9,
                },
              },
            });
          }
          return _jsonResponse({'data': <String, dynamic>{}});
        });

        await tester.pumpWidget(
          _buildTestPortal(
            activeTab: 'tong-quan',
            repository: AdminRepository(dio),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Offline error banner shown with retry button
        expect(find.text('Mất kết nối tới máy chủ'), findsOneWidget);
        expect(find.text('Thử lại'), findsOneWidget);

        // 2. Tap 'Thử lại' -> loads empty stats
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();
        expect(
          find.text('Chưa có phát sinh dữ liệu trong kỳ báo cáo này.'),
          findsOneWidget,
        );

        // 3. Switch filter to '90 ngày' -> auto switches group to 'month' and loads real series
        await tester.tap(find.text('90 ngày'));
        await tester.pumpAndSettle();
        expect(requestedGroups.last, 'month');
        expect(find.text('64'), findsOneWidget);
        expect(find.text('Doanh thu thực nhận'), findsOneWidget);
        expect(find.text('Đơn đặt thành công'), findsOneWidget);
        expect(find.textContaining('Tạm giữ chờ ở:'), findsOneWidget);
        expect(
          find.textContaining('Tiền chờ lưu trú (tạm giữ):'),
          findsOneWidget,
        );
        expect(find.text('2026-08'), findsOneWidget);
        expect(find.text('2026-09'), findsOneWidget);
      },
    );
  });

  group('2. Users Management Tab (nguoi-dung)', () {
    testWidgets(
      'debounces search (350ms), requires confirmation to lock user, blocks self-lock, and enforces admin role guard',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final searchQueries = <String>[];
        final statusUpdates = <Map<String, dynamic>>[];

        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) {
          if (options.path == '/api/users' && options.method == 'GET') {
            searchQueries.add('${options.queryParameters['search'] ?? ''}');
            return _jsonResponse({
              'success': true,
              'data': {
                'users': [
                  {
                    'userId': '1',
                    'fullName': 'Admin Chính',
                    'email': 'admin@vungtaustay.com',
                    'role': 'admin',
                    'status': 'active',
                  },
                  {
                    'userId': '42',
                    'fullName': 'Khách Hàng A',
                    'email': 'khach@example.com',
                    'role': 'guest',
                    'status': 'active',
                  },
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 2,
                  'totalPages': 1,
                },
              },
            });
          }
          if (options.path == '/api/users/42/status' &&
              options.method == 'PATCH') {
            statusUpdates.add(
              Map<String, dynamic>.from(options.data as Map),
            );
            return _jsonResponse({
              'success': true,
              'data': {'userId': '42', 'status': 'suspended'},
            });
          }
          return _jsonResponse({'data': <String, dynamic>{}});
        });

        const adminActor = User(
          id: '1',
          email: 'admin@vungtaustay.com',
          firstName: 'Admin',
          lastName: 'Chính',
          role: 'admin',
          roles: ['admin'],
        );

        await tester.pumpWidget(
          _buildTestPortal(
            activeTab: 'nguoi-dung',
            repository: AdminRepository(dio),
            actor: adminActor,
          ),
        );
        await tester.pumpAndSettle();
        expect(searchQueries.length, 1);

        // Rapid typing should debounce and only fire once after 350ms
        final searchField = find.byType(TextField).first;
        await tester.enterText(searchField, 'kh');
        await tester.pump(const Duration(milliseconds: 150));
        await tester.enterText(searchField, 'khach');
        await tester.pump(const Duration(milliseconds: 200));
        // Still only initial query before 350ms elapses from last keystroke
        expect(searchQueries.length, 1);

        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(searchQueries.length, 2);
        expect(searchQueries.last, 'khach');

        // Self-lock attempt on user #1 ('Admin Chính') is blocked immediately
        final adminRow = find.byKey(const ValueKey('admin-user-row-1'));
        expect(
          find.descendant(
            of: adminRow,
            matching: find.byKey(const ValueKey('admin-user-detail-1')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: adminRow, matching: find.text('Sửa')),
          findsNothing,
        );
        final selfLockBtn = find.descendant(
          of: adminRow,
          matching: find.byKey(const ValueKey('admin-user-lock-1')),
        );
        await tester.tap(selfLockBtn);
        await tester.pumpAndSettle();
        expect(
          find.text('Bạn không thể tự khóa tài khoản của chính mình.'),
          findsOneWidget,
        );
        expect(statusUpdates, isEmpty);

        // Locking user #42 opens confirmation modal first
        final lockGuestBtn = find.byKey(const ValueKey('admin-user-lock-42'));
        await tester.tap(lockGuestBtn);
        await tester.pumpAndSettle();
        expect(find.text('Xác nhận khóa tài khoản'), findsOneWidget);
        expect(statusUpdates, isEmpty);

        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Xác nhận khóa'),
        );
        await tester.pumpAndSettle();
        expect(statusUpdates.single, {'status': 'suspended'});
      },
    );

    testWidgets(
      'disables user mutations when actor is non-admin (host/guest)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) {
          return _jsonResponse({
            'data': {
              'users': [
                {
                  'userId': '42',
                  'fullName': 'Khách Hàng A',
                  'email': 'khach@example.com',
                  'role': 'guest',
                  'status': 'active',
                },
              ],
              'pagination': {
                'page': 1,
                'limit': 20,
                'total': 1,
                'totalPages': 1,
              },
            },
          });
        });

        const hostActor = User(
          id: '9',
          email: 'host@vungtaustay.com',
          firstName: 'Chủ',
          lastName: 'Nhà',
          role: 'host',
          roles: ['host'],
        );

        await tester.pumpWidget(
          _buildTestPortal(
            activeTab: 'nguoi-dung',
            repository: AdminRepository(dio),
            actor: hostActor,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'Chỉ Quản trị viên (Admin) mới có quyền chỉnh sửa',
          ),
          findsOneWidget,
        );
        final lockBtn = tester.widget<OutlinedButton>(
          find.byKey(const ValueKey('admin-user-lock-42')),
        );
        expect(lockBtn.onPressed, isNull);
      },
    );

    testWidgets(
      'renders user cards sorted by guest -> host -> admin and Vietnamese name order without mixing roles',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) {
          if (options.path == '/api/users' && options.method == 'GET') {
            return _jsonResponse({
              'success': true,
              'data': {
                'users': [
                  {
                    'userId': '11',
                    'fullName': 'Đặng Kim An',
                    'email': 'n23dccn001@student.ptithcm.edu.vn',
                    'role': 'guest',
                    'status': 'active',
                  },
                  {
                    'userId': '12',
                    'fullName': 'NGUYỄN VĂN A',
                    'email': 'dangkiman41005@gmail.com',
                    'role': 'host',
                    'status': 'active',
                  },
                  {
                    'userId': '1',
                    'fullName': 'Quản trị viên The Palm Villa',
                    'email': 'admin@minhthanhvilla.com',
                    'role': 'admin',
                    'status': 'active',
                  },
                  {
                    'userId': '4',
                    'fullName': 'ĐẶNG KIM AN',
                    'email': 'guest@gmail.com',
                    'phone': '0901000004',
                    'role': 'guest',
                    'status': 'active',
                  },
                  {
                    'userId': '2',
                    'fullName': 'Nguyễn Minh Thành',
                    'email': 'host.thanh@minhthanhvilla.com',
                    'role': 'host',
                    'status': 'active',
                  },
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 5,
                  'totalPages': 1,
                },
              },
            });
          }
          return _jsonResponse({'data': <String, dynamic>{}});
        });

        await tester.pumpWidget(
          _buildTestPortal(
            activeTab: 'nguoi-dung',
            repository: AdminRepository(dio),
            surfaceSize: const Size(1280, 1200),
          ),
        );
        await tester.pumpAndSettle();

        final orderedIds = ['4', '11', '2', '12', '1'];
        final ys = orderedIds
            .map(
              (id) => tester
                  .getTopLeft(find.byKey(ValueKey('admin-user-row-$id')))
                  .dy,
            )
            .toList();

        for (var i = 0; i < ys.length - 1; i++) {
          expect(
            ys[i],
            lessThan(ys[i + 1]),
            reason:
                'Expected user row ${orderedIds[i]} above ${orderedIds[i + 1]}, got y=${ys[i]} vs ${ys[i + 1]}',
          );
        }
      },
    );

    testWidgets(
      'allows changing user role in detail edit modal and prevents self-demotion',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final patchPayloads = <String, Map<String, dynamic>>{};
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) {
          if (options.path == '/api/users' && options.method == 'GET') {
            return _jsonResponse({
              'data': {
                'users': [
                  {
                    'userId': '42',
                    'fullName': 'Khách Hàng A',
                    'email': 'khach@example.com',
                    'role': 'guest',
                    'status': 'active',
                  },
                  {
                    'userId': '999',
                    'fullName': 'Admin Chính',
                    'email': 'admin@vungtaustay.com',
                    'role': 'admin',
                    'status': 'active',
                  },
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 2,
                  'totalPages': 1,
                },
              },
            });
          }
          if (options.method == 'PATCH' &&
              options.path.startsWith('/api/users/')) {
            patchPayloads[options.path] =
                Map<String, dynamic>.from(options.data as Map);
            return _jsonResponse({'data': <String, dynamic>{}});
          }
          return _jsonResponse({'data': <String, dynamic>{}});
        });

        await tester.pumpWidget(
          _buildTestPortal(
            activeTab: 'nguoi-dung',
            repository: AdminRepository(dio),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Open detail drawer -> Chỉnh sửa for user #42 and change role guest -> host
        await tester.tap(find.byKey(const ValueKey('admin-user-detail-42')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Chỉnh sửa'));
        await tester.pumpAndSettle();

        final roleDropdown =
            find.byKey(const ValueKey('admin-user-edit-role-dropdown'));
        expect(roleDropdown, findsOneWidget);
        await tester.tap(roleDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Host').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Lưu thay đổi'));
        await tester.pumpAndSettle();

        expect(
          patchPayloads['/api/users/42'],
          equals({
            'fullName': 'Khách Hàng A',
            'phone': null,
            'role': 'host',
          }),
        );

        // 2. Open detail drawer -> Chỉnh sửa for self (#999): role dropdown is disabled
        await tester.tap(find.byKey(const ValueKey('admin-user-detail-999')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Chỉnh sửa'));
        await tester.pumpAndSettle();

        final selfDropdown = tester.widget<AdminStudioPillDropdown<String>>(
          find.byKey(const ValueKey('admin-user-edit-role-dropdown')),
        );
        expect(selfDropdown.onChanged, isNull);
        expect(
          find.text('Không thể tự thay đổi vai trò Admin của chính mình.'),
          findsOneWidget,
        );
      },
    );
  });

  group('3. Listing Moderation & AI Image Analysis Tab (kiem-duyet)', () {
    testWidgets(
      'requires viewing detail before approve OR reject, handles AI unavailable, and refreshes stale list on 409 conflict',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        bool listingAlreadyModerated = false;
        int pendingFetchCount = 0;
        int approveCalls = 0;

        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) {
          if (options.path == '/api/admin/listings/pending') {
            pendingFetchCount += 1;
            return _jsonResponse({
              'data': {
                'listings': listingAlreadyModerated
                    ? const <Map<String, dynamic>>[]
                    : [
                        {
                          'listingId': '888',
                          'title': 'Biệt thự Đồi Sứ',
                          'propertyType': 'villa',
                          'city': 'Vũng Tàu',
                          'basePrice': 5500000,
                        },
                      ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': listingAlreadyModerated ? 0 : 1,
                  'totalPages': 1,
                },
              },
            });
          }
          if (options.path == '/api/admin/listings/888' &&
              options.method == 'GET') {
            return _jsonResponse({
              'data': {
                'listingId': '888',
                'title': 'Biệt thự Đồi Sứ',
                'description': 'View biển trực diện',
                'basePrice': 5500000,
                'host': {
                  'fullName': 'Chủ Nhà Đồi Sứ',
                  'email': 'host@example.com',
                  'isHostVerified': true,
                },
                'images': [
                  {
                    'imageId': '501',
                    'url': '',
                    'aiAnalysisStatus': 'completed',
                    'aiImageType': 'exterior',
                    'aiConfidence': 0.94,
                    'aiSceneTags': ['sea_view', 'pool'],
                    'aiAmenityTags': ['infinity_pool'],
                    'aiQualityWarnings': const <String>[],
                  },
                ],
              },
            });
          }
          if (options.path == '/api/ai/listings/888/analyze-images') {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.badResponse,
              response: Response(
                requestOptions: options,
                statusCode: 503,
                data: {
                  'message':
                      'OpenAI Vision service is temporarily unavailable (503).',
                },
              ),
            );
          }
          if (options.path == '/api/admin/listings/888/approve') {
            approveCalls += 1;
            listingAlreadyModerated = true;
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.badResponse,
              response: Response(
                requestOptions: options,
                statusCode: 409,
                data: {
                  'message': 'Listing is not pending approval (409).',
                },
              ),
            );
          }
          return _jsonResponse({'data': <String, dynamic>{}});
        });

        await tester.pumpWidget(
          _buildTestPortal(
            activeTab: 'kiem-duyet',
            repository: AdminRepository(dio),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Clicking 'Duyệt' before viewing detail is blocked
        await tester.tap(find.widgetWithText(ElevatedButton, 'Duyệt'));
        await tester.pumpAndSettle();
        expect(
          find.text('Vui lòng xem chi tiết căn trước khi duyệt.'),
          findsOneWidget,
        );
        expect(approveCalls, 0);

        // 2. Clicking 'Từ chối' before viewing detail is ALSO blocked
        await tester.tap(find.widgetWithText(OutlinedButton, 'Từ chối'));
        await tester.pumpAndSettle();
        expect(
          find.text('Vui lòng xem chi tiết căn trước khi từ chối.'),
          findsOneWidget,
        );

        // 3. View detail modal -> inspect AI tags -> test AI unavailable (503)
        await tester.tap(find.widgetWithText(OutlinedButton, 'Xem chi tiết'));
        await tester.pumpAndSettle();
        expect(find.text('Ảnh căn & AI Image Analysis'), findsOneWidget);
        expect(find.text('Độ tin cậy: 94%'), findsOneWidget);
        expect(find.text('sea_view'), findsOneWidget);

        await tester.tap(find.text('Phân tích lại AI toàn bộ ảnh'));
        await tester.pumpAndSettle();
        expect(
          find.text('OpenAI Vision service is temporarily unavailable (503).'),
          findsOneWidget,
        );

        // 4. Approve from detail modal -> backend returns 409 conflict -> UI shows 409 error AND refreshes stale list
        await tester.tap(find.widgetWithText(ElevatedButton, 'Duyệt căn này'));
        await tester.pumpAndSettle();

        expect(approveCalls, 1);
        expect(pendingFetchCount, 2);
        expect(
          find.text('Listing is not pending approval (409).'),
          findsOneWidget,
        );
        expect(find.text('Không có listing chờ duyệt.'), findsOneWidget);
      },
    );
  });

  group('4. Host Applications & Legacy Verifications Tab (ho-so-host)', () {
    testWidgets(
      'surfaces Legacy Verifications error with retry (no error swallowing) and masks KYC ID numbers',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        int verificationCalls = 0;
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) {
          if (options.path == '/api/admin/host-applications') {
            return _jsonResponse({
              'data': {
                'items': [
                  {
                    'applicationId': '501',
                    'contactName': 'Trần Thị Chủ Nhà',
                    'phone': '0909123456',
                    'status': 'pending',
                    'documentCount': 1,
                  },
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 1,
                  'totalPages': 1,
                },
              },
            });
          }
          if (options.path == '/api/admin/host-applications/501') {
            return _jsonResponse({
              'data': {
                'applicationId': '501',
                'contactName': 'Trần Thị Chủ Nhà',
                'phone': '0909123456',
                'idNumber': '079188006789',
                'businessAddress': '12 Thùy Vân, Vũng Tàu',
                'status': 'pending',
                'documents': [
                  {
                    'documentType': 'cccd',
                    'side': 'front',
                    'mimeType': 'application/pdf',
                    'objectKey': 'private/kyc/079188006789-front.pdf',
                    'signedUrl':
                        'https://r2.example.com/private/kyc.pdf?X-Amz-Signature=supersecret999',
                  },
                ],
              },
            });
          }
          if (options.path == '/api/admin/verifications') {
            verificationCalls += 1;
            if (verificationCalls == 1) {
              throw DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: options,
                  statusCode: 500,
                  data: {
                    'message': 'Lỗi truy vấn bảng host_verifications (500).',
                  },
                ),
              );
            }
            return _jsonResponse({
              'data': {
                'verifications': [
                  {
                    'verificationId': '701',
                    'fullName': 'Nguyễn Văn Host',
                    'verificationType': 'cccd',
                    'idNumber': '079099001234',
                    'status': 'pending',
                  },
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 1,
                  'totalPages': 1,
                },
              },
            });
          }
          return _jsonResponse({'data': <String, dynamic>{}});
        });

        await tester.pumpWidget(
          _buildTestPortal(
            activeTab: 'ho-so-host',
            repository: AdminRepository(dio),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Legacy Verifications 500 error is NOT swallowed!
        expect(
          find.text('Lỗi truy vấn bảng host_verifications (500).'),
          findsOneWidget,
        );
        expect(
          find.text('Không có bản ghi Legacy Verification nào.'),
          findsNothing,
        );

        // 2. Tap 'Thử lại' on Legacy Verifications error banner -> recovers and masks KYC ID
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();
        expect(find.text('Nguyễn Văn Host (#701)'), findsOneWidget);
        expect(find.textContaining('***1234'), findsOneWidget);
        expect(find.textContaining('079099001234'), findsNothing);

        // 3. Detail is NOT rendered inline below/beside the list; tapping info ('i') icon opens popup Dialog
        expect(
          find.byKey(const Key('admin_host_app_detail_dialog')),
          findsNothing,
        );
        expect(find.textContaining('Giấy tờ xác minh'), findsNothing);
        expect(find.text('Chi tiết'), findsNothing);
        expect(find.byIcon(LucideIcons.info), findsOneWidget);

        await tester.tap(find.byTooltip('Chi tiết'));
        await tester.pumpAndSettle();

        final detailDialogFinder = find.byKey(
          const Key('admin_host_app_detail_dialog'),
        );
        expect(detailDialogFinder, findsOneWidget);
        expect(
          find.descendant(
            of: detailDialogFinder,
            matching: find.text('Số định danh (KYC): ***6789'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('079188006789'), findsNothing);
        expect(find.textContaining('supersecret999'), findsNothing);

        // 4. Tap 'Từ chối' without typing a rejection reason:
        // Must NOT jump to top / display top error banner, but report error directly on the reason input field!
        final rejectBtnFinder =
            find.byKey(const Key('admin_host_app_reject_btn'));
        await tester.ensureVisible(rejectBtnFinder);
        await tester.pumpAndSettle();
        await tester.tap(rejectBtnFinder);
        await tester.pumpAndSettle();

        // Top error banner must NOT show the reason error
        expect(find.text('Vui lòng nhập lý do từ chối.'),
            findsOneWidget); // Found only on the field errorText, not top banner
        final reasonFieldFinder =
            find.byKey(const Key('admin_host_app_reject_reason_field'));
        expect(reasonFieldFinder, findsOneWidget);
        final reasonFieldWidget = tester.widget<TextField>(reasonFieldFinder);
        expect(
          reasonFieldWidget.decoration?.errorText,
          'Vui lòng nhập lý do từ chối.',
        );

        // Typing into the field clears the inline error
        await tester.enterText(reasonFieldFinder, 'Giấy tờ bị mờ');
        await tester.pumpAndSettle();
        final updatedField = tester.widget<TextField>(reasonFieldFinder);
        expect(updatedField.decoration?.errorText, isNull);

        // 5. Closing via 'Đóng chi tiết' dismisses the popup completely
        final closeBtnFinder = find.byTooltip('Đóng chi tiết');
        await tester.ensureVisible(closeBtnFinder);
        await tester.pumpAndSettle();
        await tester.tap(closeBtnFinder);
        await tester.pumpAndSettle();
        expect(detailDialogFinder, findsNothing);
      },
    );

    testWidgets(
      'mobile viewport (390x844) opens Host Application detail in a popup Dialog instead of rendering below list',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) {
          if (options.path == '/api/admin/host-applications') {
            return _jsonResponse({
              'data': {
                'items': [
                  {
                    'applicationId': '502',
                    'contactName': 'ĐẶNG KIM AN',
                    'phone': '0901000004',
                    'status': 'rejected',
                    'documentCount': 2,
                  },
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 3,
                  'totalPages': 1,
                },
              },
            });
          }
          if (options.path == '/api/admin/host-applications/502') {
            return _jsonResponse({
              'data': {
                'applicationId': '502',
                'contactName': 'ĐẶNG KIM AN',
                'phone': '0901000004',
                'profileType': 'individual',
                'businessAddress': 'vung tau, viet nam',
                'status': 'rejected',
                'rejectReason': 'ban dien dia chi chua chuan',
                'documents': [
                  {
                    'documentType': 'cccd',
                    'side': 'front',
                    'mimeType': 'image/jpeg',
                    'fileUrl':
                        '/api/admin/host-applications/502/documents/1/file',
                  },
                ],
              },
            });
          }
          if (options.path == '/api/admin/verifications') {
            return _jsonResponse({
              'data': {
                'verifications': const <Map<String, dynamic>>[],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 0,
                  'totalPages': 1,
                },
              },
            });
          }
          return _jsonResponse({'data': <String, dynamic>{}});
        });

        await tester.pumpWidget(
          _buildTestPortal(
            activeTab: 'ho-so-host',
            repository: AdminRepository(dio),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('admin_host_app_detail_dialog')),
          findsNothing,
        );
        expect(find.text('Chi tiết'), findsNothing);
        final docMetaCenter =
            tester.getCenter(find.textContaining('Giấy tờ: 2'));
        final infoIconCenter = tester.getCenter(find.byTooltip('Chi tiết'));
        expect((docMetaCenter.dy - infoIconCenter.dy).abs(), lessThan(4.0));
        expect(infoIconCenter.dx, greaterThan(docMetaCenter.dx));

        await tester.tap(find.byTooltip('Chi tiết'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final dialogFinder = find.byKey(
          const Key('admin_host_app_detail_dialog'),
        );
        expect(dialogFinder, findsOneWidget);
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.text('Địa chỉ kinh doanh: vung tau, viet nam'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.text(
              'Lý do từ chối trước đó: ban dien dia chi chua chuan',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.text('Giấy tờ xác minh (1)'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('Đóng chi tiết'));
        await tester.pumpAndSettle();
        expect(dialogFinder, findsNothing);
      },
    );
  });

  group('5. Role Editor Tab (phan-quyen)', () {
    testWidgets(
      'handles 409 conflict / 403 forbidden accurately without fake success and guards self-demotion',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) {
          if (options.path == '/api/users' && options.method == 'GET') {
            return _jsonResponse({
              'data': {
                'users': [
                  {
                    'userId': '55',
                    'fullName': 'Host Đang Có Phòng',
                    'email': 'host55@example.com',
                    'role': 'host',
                  },
                  {
                    'userId': '1',
                    'fullName': 'Admin Duy Nhất',
                    'email': 'admin1@example.com',
                    'role': 'admin',
                  },
                ],
                'pagination': {
                  'page': 1,
                  'limit': 50,
                  'total': 2,
                  'totalPages': 1,
                },
              },
            });
          }
          if (options.path == '/api/users/55' && options.method == 'PATCH') {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.badResponse,
              response: Response(
                requestOptions: options,
                statusCode: 409,
                data: {
                  'message':
                      'Cannot change host role while user has active listings (409).',
                },
              ),
            );
          }
          return _jsonResponse({'data': <String, dynamic>{}});
        });

        const adminActor = User(
          id: '1',
          email: 'admin1@example.com',
          firstName: 'Admin',
          lastName: 'Duy Nhất',
          role: 'admin',
          roles: ['admin'],
        );

        await tester.pumpWidget(
          _buildTestPortal(
            activeTab: 'phan-quyen',
            repository: AdminRepository(dio),
            actor: adminActor,
          ),
        );
        await tester.pumpAndSettle();

        // 1. Change user #55 from host -> guest -> backend returns 409 conflict
        final row55 = find.byKey(const ValueKey('admin-role-row-55'));
        await tester.tap(
          find.descendant(
            of: row55,
            matching: find.byType(DropdownButton<String>),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Guest').last);
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: row55,
            matching: find.widgetWithText(ElevatedButton, 'Lưu'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Cannot change host role while user has active listings (409).',
          ),
          findsOneWidget,
        );

        // 2. Admin #1 tries to demote themselves -> blocked by self-demotion guard (and Moderator is removed)
        expect(find.text('Moderator'), findsNothing);
        final row1 = find.byKey(const ValueKey('admin-role-row-1'));
        await tester.tap(
          find.descendant(
            of: row1,
            matching: find.byType(DropdownButton<String>),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Moderator'), findsNothing);
        await tester.tap(find.text('Host').last);
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: row1,
            matching: find.widgetWithText(ElevatedButton, 'Lưu'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Bạn không thể tự hạ quyền Admin của chính mình.'),
          findsOneWidget,
        );
      },
    );
  });

  group(
    '6. Mobile Responsiveness (320/360/390/430dp) & Text Scaling (1.0/1.3/1.6)',
    () {
      AdminRepository buildPopulatedRepo() {
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options) {
          if (options.path == '/api/admin/reports/revenue') {
            return _jsonResponse({
              'data': {
                'totals': {
                  'grossRevenue': 18500000,
                  'platformRevenue': 2775000,
                  'hostRevenue': 15725000,
                  'pendingStayRevenue': 8300000,
                  'pendingStayHostRevenue': 7500000,
                  'pendingStayBookingCount': 1,
                },
                'series': [
                  {
                    'period': '2026-10-25',
                    'grossRevenue': 9500000,
                    'bookingCount': 2,
                  },
                  {
                    'period': '2026-10-26',
                    'grossRevenue': 9000000,
                    'bookingCount': 3,
                  },
                ],
              },
            });
          }
          if (options.path == '/api/users') {
            return _jsonResponse({
              'data': {
                'users': [
                  {
                    'userId': '10',
                    'fullName': 'Nguyễn Minh Thành',
                    'email': 'thanh@vungtaustay.com',
                    'phone': '0909111222',
                    'role': 'host',
                    'status': 'active',
                  },
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 1,
                  'totalPages': 1,
                },
              },
            });
          }
          if (options.path == '/api/admin/listings/pending') {
            return _jsonResponse({
              'data': {
                'listings': [
                  {
                    'listingId': '99',
                    'title': 'Villa Bãi Trước Luxury',
                    'propertyType': 'villa',
                    'city': 'Vũng Tàu',
                    'basePrice': 4200000,
                  },
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 1,
                  'totalPages': 1,
                },
              },
            });
          }
          if (options.path == '/api/admin/host-applications') {
            return _jsonResponse({
              'data': {
                'items': [
                  {
                    'applicationId': '300',
                    'contactName': 'Lê Hoàng Host',
                    'phone': '0912333444',
                    'status': 'pending',
                    'documentCount': 2,
                  },
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 1,
                  'totalPages': 1,
                },
              },
            });
          }
          if (options.path == '/api/admin/verifications') {
            return _jsonResponse({
              'data': {
                'verifications': [
                  {
                    'verificationId': '701',
                    'fullName': 'Lê Hoàng Host',
                    'verificationType': 'cccd',
                    'idNumber': '079099887766',
                    'status': 'pending',
                  },
                ],
                'pagination': {
                  'page': 1,
                  'limit': 20,
                  'total': 1,
                  'totalPages': 1,
                },
              },
            });
          }
          return _jsonResponse({'data': <String, dynamic>{}});
        });
        return AdminRepository(dio);
      }

      for (final width in const [320.0, 360.0, 390.0, 430.0]) {
        testWidgets(
          'renders and scrolls all 5 Admin tabs at ${width.toInt()}dp width with textScale 1.0, 1.3 & 1.6 without overflow',
          (tester) async {
            final repo = buildPopulatedRepo();
            await tester.binding.setSurfaceSize(Size(width, 780));
            addTearDown(() => tester.binding.setSurfaceSize(null));

            for (final scale in const [1.0, 1.3, 1.6]) {
              for (final tab in const [
                'tong-quan',
                'nguoi-dung',
                'kiem-duyet',
                'ho-so-host',
                'phan-quyen',
              ]) {
                await tester.pumpWidget(
                  _buildTestPortal(
                    activeTab: tab,
                    repository: repo,
                    surfaceSize: Size(width, 780),
                    textScale: scale,
                  ),
                );
                await tester.pumpAndSettle();
                expect(tester.takeException(), isNull);

                final scrollable = find.byType(SingleChildScrollView).first;
                await tester.drag(scrollable, const Offset(0, -300));
                await tester.pumpAndSettle();
                expect(tester.takeException(), isNull);
              }
            }
          },
        );
      }

      testWidgets(
        'pinned bottom navigation bar displays Người dùng, Kiểm duyệt, Hồ sơ, Menu with >= 48x48 touch targets and switches tabs / opens Menu drawer',
        (tester) async {
          final repo = buildPopulatedRepo();
          await tester.binding.setSurfaceSize(const Size(390, 780));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            _buildTestPortal(
              activeTab: 'tong-quan',
              repository: repo,
              surfaceSize: const Size(390, 780),
            ),
          );
          await tester.pumpAndSettle();

          final bottomNavBar = find.byKey(
            const ValueKey('admin-bottom-nav-bar'),
          );
          expect(bottomNavBar, findsOneWidget);

          final overviewNav = find.byKey(
            const ValueKey('admin-bottom-nav-tong-quan'),
          );
          final usersNav = find.byKey(
            const ValueKey('admin-bottom-nav-nguoi-dung'),
          );
          final moderationNav = find.byKey(
            const ValueKey('admin-bottom-nav-kiem-duyet'),
          );
          final hostAppsNav = find.byKey(
            const ValueKey('admin-bottom-nav-ho-so-host'),
          );
          final menuNav = find.byKey(
            const ValueKey('admin-bottom-nav-menu'),
          );

          expect(overviewNav, findsOneWidget);
          expect(usersNav, findsOneWidget);
          expect(moderationNav, findsOneWidget);
          expect(hostAppsNav, findsOneWidget);
          expect(menuNav, findsOneWidget);

          expect(
            find.descendant(of: bottomNavBar, matching: find.text('Tổng quan')),
            findsOneWidget,
          );
          expect(
            find.descendant(
                of: bottomNavBar, matching: find.text('Người dùng')),
            findsOneWidget,
          );
          expect(
            find.descendant(
                of: bottomNavBar, matching: find.text('Kiểm duyệt')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: bottomNavBar, matching: find.text('Hồ sơ')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: bottomNavBar, matching: find.text('Menu')),
            findsOneWidget,
          );

          for (final navFinder in [
            overviewNav,
            usersNav,
            moderationNav,
            hostAppsNav,
            menuNav,
          ]) {
            final size = tester.getSize(navFinder);
            expect(size.width, greaterThanOrEqualTo(48));
            expect(size.height, greaterThanOrEqualTo(48));
          }

          // Tap 'Người dùng'
          await tester.tap(usersNav);
          await tester.pumpAndSettle();
          expect(find.text('Quản lý người dùng'), findsOneWidget);

          // Tap 'Kiểm duyệt'
          await tester.tap(moderationNav);
          await tester.pumpAndSettle();
          expect(find.text('Kiểm duyệt bài đăng'), findsOneWidget);

          // Tap 'Hồ sơ'
          await tester.tap(hostAppsNav);
          await tester.pumpAndSettle();
          expect(find.text('Hồ sơ host'), findsOneWidget);

          // Tap 'Menu' -> opens Drawer with full Admin navigation items
          await tester.tap(menuNav);
          await tester.pumpAndSettle();
          expect(find.text('Admin Panel'), findsOneWidget);
          expect(find.text('Phân quyền'), findsOneWidget);
          expect(find.text('Về trang khách'), findsOneWidget);
          expect(find.byIcon(AppSemanticIcons.home), findsWidgets);
          expect(find.byIcon(AppSemanticIcons.dashboard), findsWidgets);
          expect(find.byIcon(AppSemanticIcons.hostApplications), findsWidgets);
          expect(find.text('Đăng xuất'), findsOneWidget);
          expect(find.byIcon(AppSemanticIcons.logout), findsOneWidget);
          expect(find.byIcon(LucideIcons.doorOpen), findsOneWidget);
          expect(find.byIcon(LucideIcons.logOut), findsNothing);

          await tester.tap(find.text('Phân quyền'));
          await tester.pumpAndSettle();
          expect(find.text('Phân quyền hệ thống'), findsOneWidget);

          // Tap 'Tổng quan' in dock -> returns to Overview studio greeting
          await tester.tap(overviewNav);
          await tester.pumpAndSettle();
          expect(find.text('Chào, Admin System'), findsOneWidget);
        },
      );

      testWidgets(
        'renders Studio frosted BackdropFilter surfaces, grouped Bento KPI cards, and sleek SF Pro weights without w800',
        (tester) async {
          final repo = buildPopulatedRepo();
          await tester.binding.setSurfaceSize(const Size(390, 844));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            _buildTestPortal(
              activeTab: 'tong-quan',
              repository: repo,
              surfaceSize: const Size(390, 844),
            ),
          );
          await tester.pumpAndSettle();

          // Studio canvas & frosted blur surfaces (header + bottom dock)
          final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
          expect(scaffold.backgroundColor, AdminStudioTokens.canvas);
          expect(find.byType(AdminFrostedSurface), findsNWidgets(2));
          expect(find.byType(BackdropFilter), findsNWidgets(2));

          // Studio header greeting & grouped Bento KPI cards
          expect(find.text('Chào, Admin System'), findsOneWidget);
          expect(find.byType(AdminStudioGroupCard), findsWidgets);
          expect(find.byType(AdminStudioKpiCard), findsNWidgets(6));
          expect(find.byIcon(LucideIcons.arrowUpRight), findsNWidgets(6));

          // Typography uses sleek lighter weights (w400-w600, never chunky w800)
          expect(AdminStudioTokens.kpiValue.fontWeight, FontWeight.w500);
          expect(AdminStudioTokens.kpiLabel.fontWeight, FontWeight.w400);
          expect(AdminStudioTokens.headerGreeting.fontWeight, FontWeight.w600);
        },
      );

      testWidgets(
        'removes all Tải lại buttons across Admin, balances 7/30/90 ngày + Theo ngày/Theo tháng segmented bars, and aligns Role dropdown + Lưu button on 1 row',
        (tester) async {
          final repo = buildPopulatedRepo();
          await tester.binding.setSurfaceSize(const Size(390, 844));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          // 1. Overview: balanced segmented bars & no 'Tải lại'
          await tester.pumpWidget(
            _buildTestPortal(
              activeTab: 'tong-quan',
              repository: repo,
              surfaceSize: const Size(390, 844),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Tải lại'), findsNothing);
          final rangeBarFinder = find.byType(AdminStudioSegmentedBar<int>);
          final groupBarFinder = find.byType(AdminStudioSegmentedBar<String>);
          expect(rangeBarFinder, findsOneWidget);
          expect(groupBarFinder, findsOneWidget);

          // Both segmented bars align symmetrically to the exact same full width
          expect(
            tester.getSize(rangeBarFinder).width,
            equals(tester.getSize(groupBarFinder).width),
          );
          expect(
            tester.getCenter(find.text('7 ngày')).dy,
            equals(tester.getCenter(find.text('30 ngày')).dy),
          );
          expect(
            tester.getCenter(find.text('30 ngày')).dy,
            equals(tester.getCenter(find.text('90 ngày')).dy),
          );
          expect(
            tester.getCenter(find.text('Theo ngày')).dy,
            equals(tester.getCenter(find.text('Theo tháng')).dy),
          );

          // 2. Verify zero 'Tải lại' buttons on all remaining tabs
          for (final tab in [
            'nguoi-dung',
            'kiem-duyet',
            'ho-so-host',
            'phan-quyen',
          ]) {
            await tester.pumpWidget(
              _buildTestPortal(
                activeTab: tab,
                repository: repo,
                surfaceSize: const Size(390, 844),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              find.text('Tải lại'),
              findsNothing,
              reason: 'Tab $tab must not show a manual Tải lại button',
            );
          }

          // 3. On phan-quyen (390dp mobile), Role dropdown and 'Lưu' button sit on 1 horizontal row
          final firstRoleRow = find.byKey(const ValueKey('admin-role-row-10'));
          expect(firstRoleRow, findsOneWidget);
          final dropdownCenter = tester.getCenter(
            find.descendant(
              of: firstRoleRow,
              matching: find.byType(DropdownButton<String>),
            ),
          );
          final saveBtnCenter = tester.getCenter(
            find.descendant(
              of: firstRoleRow,
              matching: find.widgetWithText(ElevatedButton, 'Lưu'),
            ),
          );
          expect((dropdownCenter.dy - saveBtnCenter.dy).abs(), lessThan(2.0));
        },
      );

      testWidgets(
        'renders uploaded user avatar instead of QV initials across Admin Users and Roles tabs',
        (tester) async {
          final dio = Dio();
          dio.httpClientAdapter = _MockDioAdapter((options) {
            if (options.path == '/api/users') {
              return _jsonResponse({
                'data': {
                  'items': [
                    {
                      'userId': '999',
                      'fullName': 'Quản trị viên The Palm Villa',
                      'email': 'admin@palm.vn',
                      'role': 'admin',
                      'status': 'active',
                      'avatarUrl': null,
                    },
                    {
                      'userId': '10',
                      'fullName': 'Nguyễn Minh Thành',
                      'email': 'thanh@vungtaustay.com',
                      'role': 'host',
                      'status': 'active',
                      'avatarUrl': 'assets/images/19tranphu.jpg',
                    },
                  ],
                  'pagination': {
                    'page': 1,
                    'limit': 20,
                    'total': 2,
                    'totalPages': 1,
                  },
                },
              });
            }
            return _jsonResponse({'data': <String, dynamic>{}});
          });
          final repo = AdminRepository(dio);

          const adminWithUpdatedAvatar = User(
            id: '999',
            email: 'admin@palm.vn',
            firstName: 'Quản trị viên The Palm',
            lastName: 'Villa',
            avatarUrl: 'assets/images/casamar.jpg',
            role: 'admin',
            roles: ['admin'],
          );

          for (final tab in ['nguoi-dung', 'phan-quyen']) {
            await tester.pumpWidget(
              _buildTestPortal(
                activeTab: tab,
                repository: repo,
                actor: adminWithUpdatedAvatar,
                surfaceSize: const Size(1280, 900),
              ),
            );
            await tester.pumpAndSettle();

            expect(
              find.text('QV'),
              findsNothing,
              reason:
                  'Tab $tab must render updated avatar instead of QV initials',
            );
            expect(
              find.text('NT'),
              findsNothing,
              reason:
                  'Tab $tab must render API avatarUrl instead of NT initials',
            );
            expect(find.byType(AppImage), findsAtLeastNWidgets(2));
          }
        },
      );
    },
  );
}
