// CONFLICT-RESOLVED: Đổi tên app_header_footer.dart thành app_header.dart và gỡ bỏ export app_footer.dart nhằm tách biệt hoàn toàn thành phần Header và Footer, tránh trùng vai trò với app_footer.dart.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/di/providers.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/app_motion.dart';
import '../../app/theme/app_radii.dart';
import '../../app/theme/app_spacing.dart';
import '../../app/theme/app_typography.dart';
import '../../features/auth/presentation/view_models/auth_notifier.dart';
import '../../features/search/presentation/widgets/source_search_bar.dart';
import '../../features/trips/presentation/view_models/trips_view_model.dart';
import '../../features/trips/presentation/widgets/global_pending_booking_banner.dart';
// CONFLICT-RESOLVED: Tích hợp đa ngôn ngữ động (`context.l10n`) từ `origin/develop` (`cbb008a`) vào thanh điều hướng đầu trang `app_header.dart`.
import '../../l10n/l10n.dart';
import 'app_header_menu.dart';
import 'app_notification_bell.dart';
import 'app_semantic_icons.dart';
import 'currency_language_selector.dart';

export 'app_notification_bell.dart';

/// Biến thể thanh đầu trang tích hợp sẵn thanh tìm kiếm dạng viên thuốc ("Bạn muốn đi đâu?"),
/// nút chuông thông báo và trình đơn tài khoản dùng chung cho các phân hệ chính.
///
/// Tự động chuyển đổi ưu tiên hiển thị biểu ngữ giữ chỗ chờ thanh toán (`GlobalPendingBookingBanner`)
/// thay cho thanh tìm kiếm và chuông thông báo khi người dùng đang có đơn giữ chỗ còn hiệu lực.
class AppSearchHeader extends ConsumerWidget {
  /// Đường dẫn định tuyến hiện tại dùng để đánh dấu mục điều hướng đang hoạt động.
  final String currentPath;

  /// Cho phép ẩn biểu ngữ nhắc đơn đặt phòng đang chờ thanh toán khi màn hình đã tự hiển thị riêng.
  final bool hidePendingBanner;

  /// Khởi tạo thanh đầu trang kèm ô kích hoạt tìm kiếm thu gọn.
  const AppSearchHeader({
    super.key,
    required this.currentPath,
    this.hidePendingBanner = false,
  });

  /// Dựng `GlobalPendingBookingBanner` khi có đơn giữ chỗ hoặc `AppTopHeader` với `SourceSearchBar` thu gọn.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // CONFLICT-RESOLVED: Giữ cơ chế ưu tiên hiển thị biểu ngữ giữ chỗ `GlobalPendingBookingBanner` thay cho thanh tìm kiếm trên các tab chính từ develop.
    final activeBooking = ref.watch(activePendingBookingProvider);
    final isExcludedPath =
        currentPath.contains('/thanh-toan') || currentPath.contains('/pay');

    if (activeBooking != null && !hidePendingBanner && !isExcludedPath) {
      return Container(
        color: AppColors.surfaceBase,
        child: SafeArea(
          bottom: false,
          child: GlobalPendingBookingBanner(booking: activeBooking),
        ),
      );
    }

    return AppTopHeader(
      currentPath: currentPath,
      hidePendingBanner: true,
      centerSearchTrigger: SourceSearchBar(
        isCompact: true,
        isInHeader: true,
        onSearchSubmitted: () {
          try {
            context.push('/tim-kiem');
          } catch (_) {}
        },
      ),
    );
  }
}

/// Thanh điều hướng đầu trang đáp ứng đa kích thước màn hình, hỗ trợ chế độ phủ trong suốt trên ảnh bìa
/// (`isOverlayTop`) và chuyển cảnh mượt sang thanh tìm kiếm ghim khi cuộn trang.
///
/// Top Header / Navbar matching `Source goc/frontend/src/views/components/common/Header.tsx` & `Navbar.tsx`.
class AppTopHeader extends ConsumerWidget {
  /// Đường dẫn định tuyến hiện tại để làm nổi bật liên kết tương ứng trên màn hình lớn.
  final String currentPath;

  /// Thành phần tìm kiếm thu gọn hiển thị thay thế cụm thương hiệu/liên kết khi ghim đầu trang.
  final Widget? centerSearchTrigger;

  /// Khi bật `true`, nền thanh đầu trang trong suốt và chữ/biểu tượng chuyển sang màu trắng trên nền ảnh Hero.
  final bool isOverlayTop;

  /// Cờ ẩn biểu ngữ nhắc đơn đặt phòng đang chờ giữ chỗ ở ngay dưới thanh điều hướng.
  final bool hidePendingBanner;

  /// Khởi tạo thanh điều hướng đầu trang `AppTopHeader`.
  const AppTopHeader({
    super.key,
    this.currentPath = '/',
    this.centerSearchTrigger,
    this.isOverlayTop = false,
    this.hidePendingBanner = false,
  });

  /// Dựng bố cục thanh đầu trang thích ứng điểm ngắt Desktop (`>= 900dp`) và Mobile nhỏ (`< 380dp`).
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Giải thuật chuyển cảnh hai chiều chuẩn Apple giữa thanh thương hiệu và thanh tìm kiếm ghim:
    // Sử dụng `RepaintBoundary` cô lập toàn bộ thanh tiêu đề, `.select` tinh trên `authNotifierProvider`
    // và rút ngắn thời lượng chuyển cảnh về `220ms` theo đường cong `AppMotion.appleEaseOut`.
    final authUser = ref.watch(
      authNotifierProvider.select((s) => s.valueOrNull),
    );
    final activeLocale = ref.watch(localeProvider);
    final activeL10n = lookupAppLocalizations(Locale(activeLocale));
    final animDuration = AppMotion.resolveDuration(context, AppMotion.standard);
    return RepaintBoundary(
      child: LayoutBuilder(builder: (context, constraints) {
        // Giải thuật co giãn thanh đầu trang chống tràn ngang ở dải màn hình 1024px–1280px và hệ số chữ 1.2x:
        // Thu gọn khoảng đệm ngang về 20px dưới 1280px, hạ ngưỡng nút Host xuống 1024px kèm giới hạn chiều rộng chữ,
        // và tự động ẩn nhãn mã tiền tệ trên nút Ngôn ngữ/Tiền tệ dưới 1220px để giữ đủ không gian cho các liên kết chính.
        final screenWidth = constraints.maxWidth;
        final isDesktop = screenWidth >= 900;
        final isCompactMobile = screenWidth < 380;

        return AnimatedContainer(
          duration: animDuration,
          curve: AppMotion.appleEaseOut,
          decoration: BoxDecoration(
            color: isOverlayTop ? Colors.transparent : Colors.white,
            border: isOverlayTop
                ? null
                : const Border(
                    bottom: BorderSide(color: Color(0xFFE4E4E7), width: 1),
                  ),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: isDesktop
                ? (screenWidth >= 1280
                    ? (centerSearchTrigger != null ? 24 : 36)
                    : 20)
                : (isCompactMobile ? AppSpacing.s12 : AppSpacing.s16),
            vertical: AppSpacing.s12,
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  heightFactor: 1.0,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1440),
                    child: Row(
                      children: [
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: animDuration,
                            switchInCurve: AppMotion.appleEaseOut,
                            switchOutCurve: AppMotion.appleEaseIn,
                            layoutBuilder: (currentChild, previousChildren) {
                              return Stack(
                                alignment: Alignment.centerLeft,
                                children: [
                                  ...previousChildren,
                                  if (currentChild != null) currentChild,
                                ],
                              );
                            },
                            transitionBuilder: (child, animation) {
                              final isSearch =
                                  (child.key as ValueKey?)?.value ==
                                      'pinned_search_content';
                              if (isSearch) {
                                return SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0.0, 0.70),
                                    end: Offset.zero,
                                  ).animate(CurvedAnimation(
                                    parent: animation,
                                    curve: Curves.easeOutCubic,
                                  )),
                                  child: FadeTransition(
                                    opacity: CurvedAnimation(
                                      parent: animation,
                                      curve: const Interval(0.1, 1.0,
                                          curve: Curves.easeOut),
                                    ),
                                    child: ScaleTransition(
                                      scale: Tween<double>(
                                        begin: 0.94,
                                        end: 1.0,
                                      ).animate(CurvedAnimation(
                                        parent: animation,
                                        curve: Curves.easeOutCubic,
                                      )),
                                      child: child,
                                    ),
                                  ),
                                );
                              }
                              return SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0.0, -0.2),
                                  end: Offset.zero,
                                ).animate(CurvedAnimation(
                                  parent: animation,
                                  curve: Curves.easeOutCubic,
                                )),
                                child: FadeTransition(
                                  opacity: animation,
                                  child: child,
                                ),
                              );
                            },
                            child: centerSearchTrigger != null
                                ? KeyedSubtree(
                                    key:
                                        const ValueKey('pinned_search_content'),
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        right: isDesktop ? 16 : 8,
                                      ),
                                      child: centerSearchTrigger!,
                                    ),
                                  )
                                : KeyedSubtree(
                                    key: const ValueKey('top_header_content'),
                                    child: _buildBrandAndDesktopNav(
                                      context,
                                      l10n: activeL10n,
                                      screenWidth: screenWidth,
                                      isDesktop: isDesktop,
                                      isCompactMobile: isCompactMobile,
                                    ),
                                  ),
                          ),
                        ),
                        AnimatedSize(
                          duration: animDuration,
                          curve: AppMotion.appleEaseOut,
                          child: (centerSearchTrigger == null &&
                                  (authUser == null || !authUser.isAdmin) &&
                                  screenWidth >= 1024)
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    InkWell(
                                      key: const Key(
                                          'header_become_host_button'),
                                      onTap: () {
                                        if (authUser != null &&
                                            authUser.isHost) {
                                          context.push('/chu-nha');
                                        } else {
                                          context.push('/tro-thanh-host');
                                        }
                                      },
                                      borderRadius: BorderRadius.circular(999),
                                      child: Container(
                                        constraints:
                                            const BoxConstraints(minHeight: 48),
                                        padding: EdgeInsets.symmetric(
                                          horizontal: screenWidth >= 1280
                                              ? AppSpacing.s16
                                              : AppSpacing.s12,
                                          vertical: AppSpacing.s8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isOverlayTop
                                              ? Colors.transparent
                                              : Colors.white,
                                          borderRadius: AppRadii.roundedPill,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            ConstrainedBox(
                                              constraints: BoxConstraints(
                                                maxWidth: screenWidth >= 1280
                                                    ? 180
                                                    : 140,
                                              ),
                                              child: Text(
                                                authUser != null &&
                                                        authUser.isHost
                                                    ? activeL10n.navHostPortal
                                                    : activeL10n.navBecomeHost,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTypography.bodyMedium
                                                    .copyWith(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  height: 1.25,
                                                  color: isOverlayTop
                                                      ? Colors.white
                                                      : const Color(0xFF18181B),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                )
                              : const SizedBox.shrink(),
                        ),
                        if (isDesktop && centerSearchTrigger == null) ...[
                          HeaderCurrencyLanguageButton(
                            isOverlayTop: isOverlayTop,
                            showCodePill: screenWidth >= 1220,
                          ),
                          const SizedBox(width: AppSpacing.s4),
                        ],
                        NotificationBell(isOverlayTop: isOverlayTop),
                        const SizedBox(width: AppSpacing.s4),
                        AppHeaderMenuButton(
                          authUser: authUser,
                          isDesktop: isDesktop,
                          isOverlayTop: isOverlayTop,
                          currentPath: currentPath,
                        ),
                      ],
                    ),
                  ),
                ),
                if (!hidePendingBanner)
                  const GlobalPendingBookingHeaderBanner(
                    margin: EdgeInsets.only(top: 8),
                  ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildBrandAndDesktopNav(
    BuildContext context, {
    required AppLocalizations l10n,
    required double screenWidth,
    required bool isDesktop,
    required bool isCompactMobile,
  }) {
    final navSpacing = screenWidth >= 1280
        ? AppSpacing.s24
        : (screenWidth >= 1120 ? AppSpacing.s16 : AppSpacing.s12);
    final brandWidget = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: 48,
        maxWidth: isDesktop ? 210 : (screenWidth - 130).clamp(120.0, 220.0),
      ),
      child: InkWell(
        onTap: () => context.go('/'),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBrandIcon.minhThanhLogo(
              size: 26,
              color: isOverlayTop ? Colors.white : AppColors.iconStrong,
            ),
            if (screenWidth >= 380) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'The Palm Villa',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.sectionHeading.copyWith(
                    fontSize: isDesktop ? 19 : (isCompactMobile ? 16 : 19),
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    height: 1.25,
                    color: isOverlayTop ? Colors.white : AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return Row(
      children: [
        if (isDesktop) brandWidget else Flexible(child: brandWidget),
        if (isDesktop) ...[
          const SizedBox(width: 12),
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // CONFLICT-RESOLVED: Sử dụng khóa l10n (`navDiscover`, `navStays`, `navBlog`, `navContact`) từ `origin/develop` để thanh Header Desktop tự động đổi ngôn ngữ VI/EN/KO theo thời gian thực.
                    _NavTextLink(
                      label: l10n.navDiscover,
                      isActive: currentPath == '/',
                      isOverlayTop: isOverlayTop,
                      onTap: () => context.go('/'),
                    ),
                    SizedBox(width: navSpacing),
                    _NavTextLink(
                      label: l10n.navStays,
                      isActive: currentPath.startsWith('/search') ||
                          currentPath.startsWith('/tim-kiem') ||
                          currentPath.startsWith('/noi-luu-tru') ||
                          currentPath.startsWith('/villas'),
                      isOverlayTop: isOverlayTop,
                      onTap: () => context.push('/tim-kiem'),
                    ),
                    SizedBox(width: navSpacing),
                    _NavTextLink(
                      label: l10n.navBlog,
                      isActive: currentPath.startsWith('/blog') ||
                          currentPath.startsWith('/cam-nang'),
                      isOverlayTop: isOverlayTop,
                      onTap: () => context.push('/cam-nang'),
                    ),
                    SizedBox(width: navSpacing),
                    _NavTextLink(
                      label: l10n.navContact,
                      isActive: currentPath.startsWith('/lien-he'),
                      isOverlayTop: isOverlayTop,
                      onTap: () => context.push('/lien-he'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ] else
          const Spacer(),
      ],
    );
  }
}

class _NavTextLink extends StatelessWidget {
  final String label;
  final bool isActive;
  final bool isOverlayTop;
  final VoidCallback onTap;

  const _NavTextLink({
    required this.label,
    required this.isActive,
    this.isOverlayTop = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = isOverlayTop
        ? (isActive ? Colors.white : Colors.white.withValues(alpha: 0.85))
        : (isActive ? const Color(0xFF0F172A) : const Color(0xFF475569));

    final indicatorColor = isOverlayTop ? Colors.white : AppColors.primary;

    return InkWell(
      onTap: onTap,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: AppTypography.bodyLarge.copyWith(
                  fontFamily: AppTypography.primaryFontFamily,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                  height: 1.25,
                  color: textColor,
                ),
              ),
              const SizedBox(height: AppSpacing.s4),
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                height: 2,
                width: isActive ? 28 : 0,
                decoration: BoxDecoration(
                  color: isActive ? indicatorColor : Colors.transparent,
                  borderRadius: AppRadii.roundedPill,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
