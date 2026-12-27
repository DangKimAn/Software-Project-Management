import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/config/app_config.dart';
import '../../core/haptics/app_haptics.dart';
import '../../features/villas/domain/entities/villa.dart';
import '../theme/app_motion.dart';
import '../../features/admin/presentation/screens/admin_portal_screens.dart';
import '../../features/auth/domain/entities/user.dart';
import '../../features/auth/presentation/screens/forgot_password_screen.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../features/auth/presentation/view_models/auth_notifier.dart';
import '../../features/blog/presentation/screens/blog_detail_screen.dart';
import '../../features/blog/presentation/screens/blog_screen.dart';
import '../../features/support/presentation/screens/contact_screen.dart';
import '../../features/favorites/presentation/screens/favorites_screen.dart';
import '../../features/home/presentation/screens/home_screen.dart';
import '../../features/host/presentation/screens/host_onboarding_screens.dart';
import '../../features/host/presentation/screens/host_portal_screens.dart';
import '../../features/host/presentation/screens/host_listing_form_screen.dart';
import '../../features/messages/presentation/screens/messages_screen.dart';
import '../../features/search/presentation/screens/search_screen.dart';
import '../../features/settings/presentation/screens/settings_screen.dart';
import '../../features/support/domain/entities/support_page_models.dart';
import '../../features/support/presentation/screens/support_info_screen.dart';
import '../../features/trips/presentation/screens/guest_payment_screen.dart';
import '../../features/trips/presentation/screens/payment_result_screen.dart';
import '../../features/trips/presentation/screens/trips_screen.dart';
import '../../features/villa_detail/presentation/screens/villa_detail_screen.dart';
import '../../features/villas/presentation/screens/villa_list_screen.dart';
import '../../l10n/l10n.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../../shared/widgets/app_semantic_icons.dart';
import 'not_found_screen.dart';
import 'route_access_policy.dart';

export 'not_found_screen.dart';
export 'route_access_policy.dart' show RouteAccessLevel, RouteAccessPolicy;

/// Bộ phát tín hiệu `ChangeNotifier` cầu nối trạng thái xác thực Riverpod sang `GoRouter.refreshListenable`.
class _RouterRefreshListenable extends ChangeNotifier {
  void notify() {
    notifyListeners();
  }
}

/// Giải thuật làm sạch tham số `redirectTo` chống lỗ hổng chuyển hướng mở (Open Redirect):
/// Loại bỏ khoảng trắng thừa và kiểm định qua `AuthNotifier.isSafeRedirectPath`, trả về `null` nếu đường dẫn không an toàn.
String? _sanitizeRedirectParam(String? rawRedirectTo) {
  if (rawRedirectTo == null) return null;
  final trimmed = rawRedirectTo.trim();
  if (!AuthNotifier.isSafeRedirectPath(trimmed)) {
    return null;
  }
  return trimmed;
}

/// Normalizes custom-scheme deep links (e.g. `minhthanhvilla://thanh-toan/ket-qua?bookingId=123`)
/// into internal application paths (`/thanh-toan/ket-qua?bookingId=123`).
/// Giải thuật chuẩn hóa URI Deep Link đầu vào:
/// 1. Kiểm tra lược đồ (`scheme`): Chỉ xử lý khi `uri.hasScheme` và `scheme` trùng khớp không phân biệt hoa thường
///    với `AppConfig.deepLinkScheme` (ví dụ `minhthanhvilla://`), trả về `null` cho các đường dẫn nội bộ thông thường.
/// 2. Tái cấu trúc đường dẫn chuẩn tắc (Path Canonicalization): Trên URI custom-scheme dạng
///    `minhthanhvilla://thanh-toan/ket-qua?bookingId=123`, phần `thanh-toan` nằm ở `uri.host` còn `/ket-qua` nằm ở `uri.path`.
///    Hàm ghép nối an toàn `/${hostPart}${suffix}` hoặc chuẩn hóa dấu `/` đầu cho `rawPath` khi `host` rỗng.
/// 3. Bảo toàn `queryParameters` hợp lệ, loại bỏ tự động `fragment` / `userInfo` qua `Uri(path: ..., queryParameters: ...)`.
/// 4. Kiểm định an toàn chống Open Redirect qua `AuthNotifier.isSafeRedirectPath`; nếu không đạt chuẩn sẽ đưa về trang chủ `'/'`.
String? normalizeIncomingDeepLinkUri(Uri uri) {
  if (!uri.hasScheme) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != AppConfig.deepLinkScheme.toLowerCase()) {
    return null;
  }

  final hostPart = uri.host.trim();
  final rawPath = uri.path.trim();
  String combinedPath;
  if (hostPart.isNotEmpty) {
    final suffix = rawPath.isEmpty
        ? ''
        : (rawPath.startsWith('/') ? rawPath : '/$rawPath');
    combinedPath = '/$hostPart$suffix';
  } else {
    combinedPath = rawPath.isEmpty
        ? '/'
        : (rawPath.startsWith('/') ? rawPath : '/$rawPath');
  }

  final normalizedUri = Uri(
    path: combinedPath,
    queryParameters: uri.queryParameters.isEmpty ? null : uri.queryParameters,
  ).toString();

  if (combinedPath == '/') return '/';
  return AuthNotifier.isSafeRedirectPath(normalizedUri) ? normalizedUri : '/';
}

/// Provider cấu hình bộ định tuyến trung tâm `GoRouter` cho toàn bộ ứng dụng đa nền tảng.
final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshListenable = _RouterRefreshListenable();
  ref.onDispose(refreshListenable.dispose);

  ref.listen<AsyncValue<User?>>(authNotifierProvider, (_, __) {
    refreshListenable.notify();
  });

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      // Giải thuật điều hướng và bảo vệ phân quyền tuyến đường (RBAC Route Guard):
      // Bước 1: Chuẩn hóa URI Deep Link bên ngoài (`minhthanhvilla://...`) về đường dẫn nội bộ trước khi xét quyền.
      // Bước 2: Nếu phiên xác thực đang được xác minh bất đồng bộ (`authState.isLoading`), tạm giữ nguyên URL hiện tại
      //         để không làm mất Deep Link; lớp bọc `RouteAuthGuard` sẽ hiển thị màn chờ và ngăn dựng nội dung nhạy cảm.
      // Bước 3: Khi người dùng chưa đăng nhập (`user == null`):
      //         - Chặn mọi tuyến đường bảo vệ (`_isProtectedRoutePath`) và chuyển hướng sang `/dang-nhap?redirectTo=...` đã khử độc.
      //         - Trên các trang đăng nhập/đăng ký, loại bỏ tham số `redirectTo` nếu phát hiện dấu hiệu Open Redirect.
      // Bước 4: Khi người dùng đã xác thực (`user != null`):
      //         - Nếu truy cập lại trang đăng nhập/đăng ký, điều hướng về đích an toàn theo vai trò qua `resolvePostAuthRedirectPath`.
      //         - Chặn truy cập trái phép vào `/admin/*` nếu `!user.isAdmin` và vào `/chu-nha/*` hoặc `/host/*`
      //           nếu không phải Host hợp lệ (`!user.isHost || user.isAdmin`), đẩy về trang mặc định của vai trò tương ứng.
      final normalizedDeepLink = normalizeIncomingDeepLinkUri(state.uri);
      if (normalizedDeepLink != null) {
        return normalizedDeepLink;
      }

      final path = state.uri.path.isEmpty ? '/' : state.uri.path;
      final fullLocation = state.uri.toString();
      final authState = ref.read(authNotifierProvider);

      // While session verification is in flight, keep the current location so
      // deep links are preserved; RouteAuthGuard prevents protected widgets
      // from rendering until verification finishes.
      if (authState.isLoading) {
        return null;
      }

      final user = authState.valueOrNull;

      if (user == null) {
        if (RouteAccessPolicy.isProtectedRoutePath(path)) {
          final safeRedirect = AuthNotifier.isSafeRedirectPath(fullLocation)
              ? fullLocation
              : path;
          return Uri(
            path: '/dang-nhap',
            queryParameters: <String, String>{'redirectTo': safeRedirect},
          ).toString();
        }

        if (RouteAccessPolicy.isAuthEntryPath(path)) {
          final rawRedirect = state.uri.queryParameters['redirectTo'];
          if (rawRedirect != null &&
              !AuthNotifier.isSafeRedirectPath(rawRedirect)) {
            return path;
          }
        }
        return null;
      }

      // User is authenticated and verified
      if (RouteAccessPolicy.isAuthEntryPath(path)) {
        return AuthNotifier.resolvePostAuthRedirectPath(
          user,
          redirectTo: state.uri.queryParameters['redirectTo'],
        );
      }

      return RouteAccessPolicy.resolveRestrictedRouteRedirect(user, state.uri);
    },
    errorBuilder: (context, state) => NotFoundScreen(
      requestedLocation: state.uri.toString(),
    ),
    routes: [
      // Stateful Navigation Shell for 4-Tab Mobile Navigation
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return ScaffoldWithBottomNavBar(
            navigationShell: navigationShell,
            state: state,
          );
        },
        branches: [
          // Branch 0: Home Discovery (/)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          // Branch 1: Guest Messages (/messages, /tin-nhan)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/messages',
                builder: (context, state) {
                  final convId = state.uri.queryParameters['conversationId'];
                  return RouteAuthGuard(
                    accessLevel: RouteAccessLevel.nonAdminAuthenticated,
                    child: MessagesScreen(initialConversationId: convId),
                  );
                },
              ),
              GoRoute(
                path: '/tin-nhan',
                builder: (context, state) {
                  final convId = state.uri.queryParameters['conversationId'];
                  return RouteAuthGuard(
                    accessLevel: RouteAccessLevel.nonAdminAuthenticated,
                    child: MessagesScreen(initialConversationId: convId),
                  );
                },
              ),
            ],
          ),
          // Branch 2: Guest Trips / My Bookings (/trips, /account/trips)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/trips',
                builder: (context, state) => const RouteAuthGuard(
                  accessLevel: RouteAccessLevel.nonAdminAuthenticated,
                  child: TripsScreen(),
                ),
              ),
              GoRoute(
                path: '/account/trips',
                builder: (context, state) => const RouteAuthGuard(
                  accessLevel: RouteAccessLevel.nonAdminAuthenticated,
                  child: TripsScreen(),
                ),
              ),
            ],
          ),
          // Branch 3: Account Profile & Settings (/settings, /account/profile)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (context, state) => const RouteAuthGuard(
                  accessLevel: RouteAccessLevel.authenticated,
                  child: SettingsScreen(),
                ),
              ),
              GoRoute(
                path: '/account/profile',
                builder: (context, state) => const RouteAuthGuard(
                  accessLevel: RouteAccessLevel.authenticated,
                  child: SettingsScreen(),
                ),
              ),
            ],
          ),
        ],
      ),

      // ── Discovery, Search, Blog & Contact ──
      GoRoute(
        path: '/villas',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: VillaListScreen(
            initialQueryParameters: state.uri.queryParameters,
          ),
        ),
      ),
      GoRoute(
        path: '/search',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: SearchScreen(
            initialQueryParameters: state.uri.queryParameters,
          ),
        ),
      ),
      GoRoute(
        path: '/noi-luu-tru',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: SearchScreen(
            initialQueryParameters: state.uri.queryParameters,
          ),
        ),
      ),
      GoRoute(
        path: '/tim-kiem',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: SearchScreen(
            initialQueryParameters: state.uri.queryParameters,
          ),
        ),
      ),
      GoRoute(
        path: '/blog',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const BlogScreen(),
        ),
      ),
      GoRoute(
        path: '/cam-nang',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const BlogScreen(),
        ),
      ),
      GoRoute(
        path: '/blog/:slug',
        pageBuilder: (context, state) {
          final slug = state.pathParameters['slug'] ?? '';
          return _buildSlideTransitionPage(
            state: state,
            child: BlogDetailScreen(slug: slug),
          );
        },
      ),
      GoRoute(
        path: '/cam-nang/:slug',
        pageBuilder: (context, state) {
          final slug = state.pathParameters['slug'] ?? '';
          return _buildSlideTransitionPage(
            state: state,
            child: BlogDetailScreen(slug: slug),
          );
        },
      ),
      GoRoute(
        path: '/lien-he',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const ContactScreen(),
        ),
      ),
      GoRoute(
        path: '/ho-tro/huong-dan-dat-phong',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const SupportInfoScreen(
            pageType: SupportPageType.bookingGuide,
          ),
        ),
      ),
      GoRoute(
        path: '/ho-tro/chinh-sach-huy-phong',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const SupportInfoScreen(
            pageType: SupportPageType.cancellationPolicy,
          ),
        ),
      ),
      GoRoute(
        path: '/ho-tro/khieu-nai-gop-y',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const SupportInfoScreen(
            pageType: SupportPageType.complaintsFeedback,
          ),
        ),
      ),
      GoRoute(
        path: '/ho-tro/cau-hoi-thuong-gap',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const SupportInfoScreen(
            pageType: SupportPageType.faq,
          ),
        ),
      ),
      GoRoute(
        path: '/faq',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const SupportInfoScreen(
            pageType: SupportPageType.faq,
          ),
        ),
      ),
      GoRoute(
        path: '/ve-chung-toi',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const SupportInfoScreen(
            pageType: SupportPageType.aboutUs,
          ),
        ),
      ),
      GoRoute(
        path: '/kham-pha-vung-tau',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const SupportInfoScreen(
            pageType: SupportPageType.exploreVungTau,
          ),
        ),
      ),
      GoRoute(
        path: '/dich-vu-di-kem',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const SupportInfoScreen(
            pageType: SupportPageType.addonServices,
          ),
        ),
      ),
      GoRoute(
        path: '/uu-dai-thanh-vien',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const SupportInfoScreen(
            pageType: SupportPageType.memberOffers,
          ),
        ),
      ),
      GoRoute(
        path: '/news',
        redirect: (context, state) => '/lien-he',
      ),

      // ── Villa Detail & Host Messaging ──
      GoRoute(
        path: '/villas/:id',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          final preview = state.extra is Villa ? state.extra as Villa : null;
          return _buildSlideTransitionPage(
            state: state,
            child: VillaDetailScreen(villaId: id, initialVilla: preview),
          );
        },
      ),
      GoRoute(
        path: '/villa/:villaId',
        pageBuilder: (context, state) {
          final id = state.pathParameters['villaId'] ?? '';
          final preview = state.extra is Villa ? state.extra as Villa : null;
          return _buildSlideTransitionPage(
            state: state,
            child: VillaDetailScreen(villaId: id, initialVilla: preview),
          );
        },
      ),
      GoRoute(
        path: '/villa/:villaId/nhan-tin-host',
        pageBuilder: (context, state) {
          final villaId = state.pathParameters['villaId'] ?? '';
          return _buildProtectedSlidePage(
            state: state,
            accessLevel: RouteAccessLevel.nonAdminAuthenticated,
            child: HostMessageScreen(villaId: villaId),
          );
        },
      ),

      // ── Auth Routes (Source goc + Legacy aliases) ──
      GoRoute(
        path: '/login',
        pageBuilder: (context, state) {
          final redirectTo = _sanitizeRedirectParam(
            state.uri.queryParameters['redirectTo'],
          );
          return _buildSlideTransitionPage(
            state: state,
            child: LoginScreen(redirectTo: redirectTo),
          );
        },
      ),
      GoRoute(
        path: '/dang-nhap',
        pageBuilder: (context, state) {
          final redirectTo = _sanitizeRedirectParam(
            state.uri.queryParameters['redirectTo'],
          );
          return _buildSlideTransitionPage(
            state: state,
            child: LoginScreen(redirectTo: redirectTo),
          );
        },
      ),
      GoRoute(
        path: '/register',
        pageBuilder: (context, state) {
          final redirectTo = _sanitizeRedirectParam(
            state.uri.queryParameters['redirectTo'],
          );
          return _buildSlideTransitionPage(
            state: state,
            child: RegisterScreen(redirectTo: redirectTo),
          );
        },
      ),
      GoRoute(
        path: '/dang-ky',
        pageBuilder: (context, state) {
          final redirectTo = _sanitizeRedirectParam(
            state.uri.queryParameters['redirectTo'],
          );
          return _buildSlideTransitionPage(
            state: state,
            child: RegisterScreen(redirectTo: redirectTo),
          );
        },
      ),
      GoRoute(
        path: '/forgot-password',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const ForgotPasswordScreen(),
        ),
      ),
      GoRoute(
        path: '/quen-mat-khau',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const ForgotPasswordScreen(),
        ),
      ),

      // ── Booking Queue, Payments & Wishlist / Favorites (Authenticated) ──
      GoRoute(
        path: '/gio-cho-dat',
        // Retired queue: old links must not reopen its UI.
        redirect: (context, state) => '/account/trips',
      ),
      GoRoute(
        path: '/favorites',
        pageBuilder: (context, state) => _buildProtectedSlidePage(
          state: state,
          accessLevel: RouteAccessLevel.nonAdminAuthenticated,
          child: const FavoritesScreen(),
        ),
      ),
      GoRoute(
        path: '/yeu-thich',
        pageBuilder: (context, state) => _buildProtectedSlidePage(
          state: state,
          accessLevel: RouteAccessLevel.nonAdminAuthenticated,
          child: const FavoritesScreen(),
        ),
      ),
      GoRoute(
        path: '/thanh-toan/ket-qua',
        pageBuilder: (context, state) {
          final qp = state.uri.queryParameters;
          return _buildProtectedSlidePage(
            state: state,
            accessLevel: RouteAccessLevel.nonAdminAuthenticated,
            child: PaymentResultScreen(
              bookingId: qp['bookingId'],
              paymentId: qp['paymentId'],
              status: qp['status'] ?? 'pending',
              method: qp['method'] ?? qp['provider'],
              amount: int.tryParse(qp['amount'] ?? ''),
            ),
          );
        },
      ),
      GoRoute(
        path: '/thanh-toan/:bookingId',
        pageBuilder: (context, state) {
          final bookingId = state.pathParameters['bookingId'] ?? '';
          return _buildProtectedSlidePage(
            state: state,
            accessLevel: RouteAccessLevel.nonAdminAuthenticated,
            child: GuestPaymentScreen(bookingId: bookingId),
          );
        },
      ),

      // ── Host Onboarding (/tro-thanh-host/*) ──
      GoRoute(
        path: '/tro-thanh-host',
        pageBuilder: (context, state) => _buildSlideTransitionPage(
          state: state,
          child: const TroThanhHostLandingScreen(),
        ),
      ),
      GoRoute(
        path: '/tro-thanh-host/dang-ky',
        pageBuilder: (context, state) => _buildProtectedSlidePage(
          state: state,
          accessLevel: RouteAccessLevel.guestOnboardingOnly,
          child: const DangKyHostScreen(),
        ),
      ),
      GoRoute(
        path: '/tro-thanh-host/trang-thai',
        pageBuilder: (context, state) => _buildProtectedSlidePage(
          state: state,
          accessLevel: RouteAccessLevel.guestOnboardingOnly,
          child: const TrangThaiHostScreen(),
        ),
      ),

      // ── Host Portal (/chu-nha/* & /host/*) — Host-only ──
      GoRoute(
        path: '/chu-nha',
        redirect: (context, state) async {
          try {
            final userId = ref.read(authNotifierProvider).valueOrNull?.id;
            final prefs = await SharedPreferences.getInstance();
            final scopedKey =
                RouteAccessPolicy.scopedHostSectionPrefsKey(userId);
            final cached = prefs.getString(scopedKey);
            if (cached != null && cached.isNotEmpty && cached != 'tong-quan') {
              final section = HostPortalSection.fromSlug(cached);
              if (section != HostPortalSection.overview) {
                return '/chu-nha/${section.routeSlug}';
              }
            }
          } catch (_) {}
          return '/chu-nha/tong-quan';
        },
      ),
      GoRoute(
        path: '/chu-nha/cho-nghi/them-moi',
        pageBuilder: (context, state) {
          final listingId = state.uri.queryParameters['listingId'];
          return _buildProtectedSlidePage(
            state: state,
            accessLevel: RouteAccessLevel.hostOnly,
            child: HostListingFormScreen(
              listingId: listingId,
              stepMode: listingId == null,
            ),
          );
        },
      ),
      GoRoute(
        path: '/chu-nha/khach',
        redirect: (context, state) => '/chu-nha/khach-luu-tru',
      ),
      GoRoute(
        path: '/chu-nha/lich',
        redirect: (context, state) => '/chu-nha/lich-luu-tru',
      ),
      GoRoute(
        path: '/chu-nha/them-moi',
        redirect: (context, state) => '/chu-nha/cho-nghi/them-moi',
      ),
      GoRoute(
        path: '/chu-nha/them-cho-nghi',
        redirect: (context, state) => '/chu-nha/cho-nghi/them-moi',
      ),
      GoRoute(
        path: '/chu-nha/tin-nhan',
        redirect: (context, state) {
          final query = state.uri.query;
          return query.isEmpty ? '/host/tin-nhan' : '/host/tin-nhan?$query';
        },
      ),
      GoRoute(
        path: '/host',
        redirect: (context, state) => '/chu-nha/tong-quan',
      ),
      GoRoute(
        path: '/host/khach',
        redirect: (context, state) => '/chu-nha/khach-luu-tru',
      ),
      // Giải thuật vỏ bền vững bằng `ShellRoute` chuẩn GoRouter cho Cổng Chủ nhà:
      // Giữ nguyên thực thể `HostPortalScreen` giữa các lần chuyển phân khu mà mỗi `GoRoute` con vẫn mang `state.pageKey` duy nhất,
      // loại bỏ hoàn toàn lỗi crash `Duplicate Page.key` ngay cả khi có lệnh `context.push` từ thông báo hoặc deep link.
      ShellRoute(
        builder: (context, state, child) {
          final sectionSlug = _resolveHostPortalSectionSlug(state.uri.path);
          final convId = state.uri.queryParameters['conversationId'];
          return Stack(
            fit: StackFit.expand,
            children: [
              Offstage(offstage: true, child: child),
              RouteAuthGuard(
                accessLevel: RouteAccessLevel.hostOnly,
                child: HostPortalScreen(
                  section: sectionSlug,
                  initialConversationId: convId,
                ),
              ),
            ],
          );
        },
        routes: [
          GoRoute(
            path: '/chu-nha/tong-quan',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/chu-nha/cho-nghi',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/chu-nha/dat-phong',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/chu-nha/lich-luu-tru',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/chu-nha/khach-luu-tru',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/host/tin-nhan',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/chu-nha/thanh-toan',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/chu-nha/danh-gia',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/chu-nha/bao-cao',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/chu-nha/ho-tro',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/chu-nha/cai-dat',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
        ],
      ),

      // ── Admin Portal (/admin/*) — Admin-only (`ShellRoute` chống trùng `Page.key`) ──
      ShellRoute(
        builder: (context, state, child) {
          final activeTab = _resolveAdminPortalTabSlug(state.uri.path);
          final convId = state.uri.queryParameters['conversationId'];
          return Stack(
            fit: StackFit.expand,
            children: [
              Offstage(offstage: true, child: child),
              RouteAuthGuard(
                accessLevel: RouteAccessLevel.adminOnly,
                child: AdminPortalScreen(
                  activeTab: activeTab,
                  initialConversationId: convId,
                ),
              ),
            ],
          );
        },
        routes: [
          GoRoute(
            path: '/admin',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/admin/nguoi-dung',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/admin/kiem-duyet',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/admin/ho-so-host',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/admin/phan-quyen',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/admin/phi-nen-tang',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/admin/chi-tra',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/admin/bao-cao',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/admin/nhat-ky',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
          GoRoute(
            path: '/admin/tin-nhan',
            pageBuilder: (context, state) => _buildShellLeafPage(state),
          ),
        ],
      ),
    ],
  );
});

/// Phân giải slug phân khu Cổng Chủ nhà từ đường dẫn URI hiện hành cho `ShellRoute`.
String _resolveHostPortalSectionSlug(String path) {
  final clean = RouteAccessPolicy.normalizePath(path);
  if (clean == '/host/tin-nhan' || clean == '/chu-nha/tin-nhan') {
    return 'tin-nhan';
  }
  if (clean.startsWith('/chu-nha/')) {
    final slug = clean.substring('/chu-nha/'.length).trim();
    if (slug.isNotEmpty) return slug;
  }
  return 'tong-quan';
}

/// Phân giải mã tab Cổng Quản trị viên từ đường dẫn URI hiện hành cho `ShellRoute`.
String _resolveAdminPortalTabSlug(String path) {
  final clean = RouteAccessPolicy.normalizePath(path);
  if (clean.startsWith('/admin/')) {
    final slug = clean.substring('/admin/'.length).trim();
    if (slug.isNotEmpty) return slug;
  }
  return 'tong-quan';
}

/// Dựng trang lá tối giản mang `state.pageKey` duy nhất bên trong `ShellRoute` để triệt tiêu lỗi trùng `Page.key`.
NoTransitionPage<void> _buildShellLeafPage(GoRouterState state) {
  return NoTransitionPage<void>(
    key: state.pageKey,
    child: const SizedBox.shrink(),
  );
}

/// Dựng trang chuyển cảnh mượt chuẩn Apple kết hợp lớp bảo vệ phân quyền `RouteAuthGuard`.
Page<void> _buildProtectedSlidePage({
  required GoRouterState state,
  required RouteAccessLevel accessLevel,
  required Widget child,
}) {
  return _buildSlideTransitionPage(
    state: state,
    child: RouteAuthGuard(
      accessLevel: accessLevel,
      child: child,
    ),
  );
}

/// Giải thuật điều phối chuyển trang đa nền tảng chuẩn Apple (`Apple Adaptive Page Transition`):
/// - Trên thiết bị di động (`!kIsWeb`): dùng `CupertinoPage` bản địa mang lại chuyển động trượt ngang parallax 120Hz
///   và cử chỉ vuốt cạnh trái màn hình để quay lại (Interactive Edge-Swipe Back) mượt theo ngón tay, không tạo `saveLayer` mờ toàn màn hình.
/// - Trên Flutter Web (`kIsWeb`): dùng `FadeTransition` siêu gọn `160ms` theo đường cong `AppMotion.appleEaseOut`
///   (tự động về `Duration.zero` khi bật Reduce Motion).
Page<void> _buildSlideTransitionPage({
  required GoRouterState state,
  required Widget child,
}) {
  if (!kIsWeb) {
    return CupertinoPage<void>(
      key: state.pageKey,
      child: child,
    );
  }
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: AppMotion.webPageFade,
    reverseTransitionDuration: AppMotion.webPageFade,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (AppMotion.isReduceMotionEnabled(context)) {
        return child;
      }
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: AppMotion.appleEaseOut,
        ),
        child: child,
      );
    },
  );
}

/// Prevents protected screens from mounting or rendering while the auth session
/// is still unverified (`authState.isLoading`) or when the current user lacks
/// the required role while a redirect is scheduled.
/// Widget bảo vệ cấp độ cây giao diện ngăn chặn dựng màn hình nhạy cảm khi phiên chưa xác minh xong hoặc thiếu quyền hạn.
class RouteAuthGuard extends ConsumerWidget {
  final RouteAccessLevel accessLevel;
  final Widget child;

  const RouteAuthGuard({
    super.key,
    required this.accessLevel,
    required this.child,
  });

  bool _isAuthorized(User? user) {
    return RouteAccessPolicy.isAuthorized(accessLevel, user);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authNotifierProvider);
    if (authState.isLoading) {
      return const SessionVerificationLoadingView();
    }
    final user = authState.valueOrNull;
    if (!_isAuthorized(user)) {
      return const SessionVerificationLoadingView();
    }
    return child;
  }
}

/// Màn hình chờ tối giản hiển thị trong lúc đang xác minh phiên đăng nhập hoặc đang thực thi chuyển hướng phân quyền.
class SessionVerificationLoadingView extends StatelessWidget {
  const SessionVerificationLoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.surfaceBase,
      body: Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: AppColors.iconStrong,
          ),
        ),
      ),
    );
  }
}

/// Khung giao diện `Scaffold` chứa thanh điều hướng đáy 4 tab cho thiết bị di động và tự động ẩn thanh đáy trên màn hình rộng (`>= 1024dp`).
class ScaffoldWithBottomNavBar extends StatelessWidget {
  final StatefulNavigationShell navigationShell;
  final GoRouterState? state;

  const ScaffoldWithBottomNavBar({
    super.key,
    required this.navigationShell,
    this.state,
  });

  /// Giải thuật chuẩn hóa và nhận diện chính xác tab đang hoạt động dựa trên URI route thực tế:
  /// Khắc phục triệt để lỗi gạch đỏ sai tab khi điều hướng từ màn hình phụ (ví dụ Account -> Message) sang nhánh khác.
  static int resolveActiveTabIndex({
    required String path,
    required int fallbackIndex,
  }) {
    final clean = path.split('?').first.toLowerCase();
    if (clean == '/messages' ||
        clean.startsWith('/messages/') ||
        clean == '/tin-nhan' ||
        clean.startsWith('/tin-nhan/')) {
      return 1;
    }
    if (clean == '/trips' ||
        clean.startsWith('/trips/') ||
        clean == '/account/trips' ||
        clean.startsWith('/account/trips/')) {
      return 2;
    }
    if (clean == '/settings' ||
        clean.startsWith('/settings/') ||
        clean == '/account/profile' ||
        clean.startsWith('/account/profile/')) {
      return 3;
    }
    if (clean == '/' || clean.isEmpty) {
      return 0;
    }
    return fallbackIndex;
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 1024;
    if (isWide) {
      return Scaffold(body: navigationShell);
    }

    final l10n = context.l10n;
    final tabs = [
      (icon: LucideIcons.compass, label: l10n.navDiscover),
      (icon: AppSemanticIcons.messageHost, label: l10n.navMessages),
      (icon: AppSemanticIcons.bookings, label: l10n.navTrips),
      (icon: AppSemanticIcons.userProfile, label: l10n.navAccount),
    ];

    final currentPath = state?.uri.path ??
        state?.matchedLocation ??
        (context.mounted ? GoRouterState.of(context).uri.path : '');
    final activeIndex = resolveActiveTabIndex(
      path: currentPath,
      fallbackIndex: navigationShell.currentIndex,
    );

    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surfaceBase,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 60,
            child: Row(
              children: List.generate(tabs.length, (index) {
                final tab = tabs[index];
                final isSelected = activeIndex == index;
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      AppHaptics.selection();
                      navigationShell.goBranch(
                        index,
                        initialLocation: index == activeIndex,
                      );
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            tab.icon,
                            size: 20,
                            color: isSelected
                                ? AppColors.iconStrong
                                : AppColors.iconMuted,
                          ),
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Text(
                              tab.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: AppTypography.textFontFamily,
                                fontFamilyFallback: AppTypography.fontFallbacks,
                                fontSize: 10.5,
                                fontWeight: isSelected
                                    ? FontWeight.w500
                                    : FontWeight.w400,
                                letterSpacing: -0.02,
                                height: 1.35,
                                color: isSelected
                                    ? AppColors.textStrong
                                    : AppColors.textMuted,
                              ),
                            ),
                          ),
                          AnimatedContainer(
                            duration: AppMotion.resolveDuration(
                              context,
                              AppMotion.fast,
                            ),
                            curve: AppMotion.appleEaseOut,
                            width: isSelected ? 24 : 0,
                            height: 2,
                            margin: const EdgeInsets.only(top: 4),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.primary
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}
