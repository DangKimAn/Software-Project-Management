import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/di/providers.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_motion.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/animations/shimmer_loading.dart';
import '../../../../shared/animations/source_animations.dart';
import '../../../../shared/widgets/app_empty_view.dart';
import '../../../../shared/widgets/app_error_view.dart';
import '../../../../shared/widgets/app_header.dart';
import '../../../../shared/widgets/vung_tau_map_picker.dart';
import '../../../search/presentation/widgets/source_search_bar.dart';
import '../widgets/property_card.dart';

/// Màn hình danh sách tìm kiếm và khám phá biệt thự tích hợp thanh lọc, bản đồ Vũng Tàu trực tiếp và phân trang.
///
/// Complete port of `Source goc/frontend/src/views/pages/Search/SearchPage.tsx`.
class VillaListScreen extends ConsumerStatefulWidget {
  /// Tham số truy vấn URL khởi tạo khi mở trực tiếp trang tìm kiếm có bộ lọc trên đường dẫn.
  final Map<String, String> initialQueryParameters;

  /// Khởi tạo màn hình danh sách biệt thự `VillaListScreen`.
  const VillaListScreen({
    super.key,
    this.initialQueryParameters = const <String, String>{},
  });

  @override
  ConsumerState<VillaListScreen> createState() => _VillaListScreenState();
}

class _VillaListScreenState extends ConsumerState<VillaListScreen> {
  final ScrollController _scrollController = ScrollController();
  late final ScrollVisibilityTracker _scrollTracker;
  // Giải thuật cô lập ẩn/hiện Header bằng `ValueNotifier` để không rebuild cả trang khi cuộn:
  final ValueNotifier<bool> _isHeaderVisibleNotifier =
      ValueNotifier<bool>(true);
  bool _showInlineMap = false;
  bool _hydratedFromUrl = false;

  @override
  void initState() {
    super.initState();
    _scrollTracker = ScrollVisibilityTracker(
      onChanged: (isVisible, _) {
        if (mounted && _isHeaderVisibleNotifier.value != isVisible) {
          _isHeaderVisibleNotifier.value = isVisible;
        }
      },
    );
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _hydratedFromUrl) return;
      _hydratedFromUrl = true;
      if (widget.initialQueryParameters.isNotEmpty) {
        // Hydrate từ trạng thái bộ lọc sạch `const VillaFilterState()` để deep link không dính bộ lọc cũ của phiên trước.
        final next = VillaFilterState.fromQueryParameters(
          widget.initialQueryParameters,
          base: const VillaFilterState(),
        );
        ref.read(villaFilterProvider.notifier).state = next;
        if (next.lat != null && next.lng != null) {
          setState(() => _showInlineMap = true);
        }
      } else {
        _syncFilterToUrl(ref.read(villaFilterProvider));
      }
    });
  }

  /// Giải thuật đồng bộ hai chiều trạng thái bộ lọc với thanh địa chỉ trình duyệt (`URL Query Sync`):
  /// Chỉ cập nhật `context.replace(...)` khi tập tham số mới khác với query hiện tại trên `GoRouterState`,
  /// giúp người dùng F5 hoặc sao chép liên kết tìm kiếm đều giữ nguyên mọi tiêu chí lọc và phân trang.
  void _syncFilterToUrl(VillaFilterState next) {
    try {
      final router = GoRouter.maybeOf(context);
      if (router == null) return;
      final currentUri = GoRouterState.of(context).uri;
      final path = currentUri.path.isNotEmpty ? currentUri.path : '/tim-kiem';
      final nextParams = next.toQueryParameters();
      final nextUri = Uri(
        path: path,
        queryParameters: nextParams.isEmpty ? null : nextParams,
      );
      if (currentUri.toString() != nextUri.toString()) {
        Router.neglect(context, () => router.replace<void>(nextUri.toString()));
      }
    } catch (_) {
      // Bỏ qua trong môi trường kiểm thử widget không gắn GoRouterState.
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    _scrollTracker.onScroll(
      _scrollController.offset,
      MediaQuery.sizeOf(context).height,
    );
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _isHeaderVisibleNotifier.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<VillaFilterState>(villaFilterProvider, (prev, next) {
      if (prev != next) {
        _syncFilterToUrl(next);
      }
    });
    final paginatedAsync = ref.watch(villaPaginatedProvider);
    final filter = ref.watch(villaFilterProvider);
    final activeL10n =
        lookupAppLocalizations(Locale(ref.watch(localeProvider)));

    return Scaffold(
      backgroundColor: AppColors.surfaceBase,
      body: Column(
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: _isHeaderVisibleNotifier,
            builder: (context, isVisible, headerChild) {
              return ClipRect(
                child: AnimatedAlign(
                  alignment: Alignment.bottomCenter,
                  heightFactor: isVisible ? 1.0 : 0.0,
                  duration: AppMotion.resolveDuration(
                    context,
                    AppMotion.fast,
                  ),
                  curve: AppMotion.appleEaseOut,
                  child: headerChild,
                ),
              );
            },
            child: const AppTopHeader(currentPath: '/search'),
          ),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.primary,
              onRefresh: () async => ref.invalidate(villaPaginatedProvider),
              child: CustomScrollView(
                controller: _scrollController,
                scrollCacheExtent: const ScrollCacheExtent.pixels(
                  AppMotion.defaultListCacheExtent,
                ),
                slivers: [
                  // Search Bar & Filter Controls Header
                  SliverToBoxAdapter(
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1200),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SourceSearchBar(
                                onSearchSubmitted: () =>
                                    ref.invalidate(villaPaginatedProvider),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        showStayFilterModal(context, ref),
                                    icon: const Icon(
                                      LucideIcons.slidersHorizontal,
                                      size: 16,
                                      color: AppColors.iconStrong,
                                    ),
                                    label: Text(
                                      filter.activeFilterCount > 0
                                          ? activeL10n.searchFilterActiveBtn(
                                              filter.activeFilterCount,
                                            )
                                          : activeL10n.searchFilterBtn,
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => setState(
                                      () => _showInlineMap = !_showInlineMap,
                                    ),
                                    icon: const Icon(
                                      LucideIcons.map,
                                      size: 16,
                                      color: AppColors.iconStrong,
                                    ),
                                    label: Text(
                                      _showInlineMap
                                          ? activeL10n.searchHideMapBtn
                                          : activeL10n.searchShowMapBtn,
                                    ),
                                  ),
                                  if (filter.searchQuery.isNotEmpty ||
                                      filter.locationGroup != null ||
                                      filter.lat != null ||
                                      filter.activeFilterCount > 0 ||
                                      filter.effectiveGuests > 0 ||
                                      filter.checkIn != null ||
                                      filter.checkOut != null ||
                                      filter.pets > 0 ||
                                      filter.infants > 0)
                                    TextButton(
                                      onPressed: () {
                                        ref
                                            .read(villaFilterProvider.notifier)
                                            .state = const VillaFilterState();
                                      },
                                      child: Text(
                                        activeL10n.searchClearAllBtn,
                                        style: const TextStyle(
                                          color: AppColors.primary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              if (_showInlineMap) ...[
                                const SizedBox(height: 14),
                                VungTauMapPicker(
                                  initialLat: filter.lat ??
                                      VungTauMapConstants.defaultLat,
                                  initialLng: filter.lng ??
                                      VungTauMapConstants.defaultLng,
                                  radiusMeters: filter.radius ??
                                      VungTauMapConstants.defaultRadiusMeters,
                                  height: 280,
                                  onLocationChanged: (lat, lng, label) {
                                    ref
                                        .read(villaFilterProvider.notifier)
                                        .update(
                                          (s) => s.copyWith(
                                            searchQuery: '',
                                            lat: lat,
                                            lng: lng,
                                            radius: s.radius ??
                                                VungTauMapConstants
                                                    .defaultRadiusMeters,
                                            clearLocationGroup: true,
                                            page: 1,
                                          ),
                                        );
                                  },
                                  onRadiusChanged: (radius) {
                                    ref
                                        .read(villaFilterProvider.notifier)
                                        .update(
                                          (s) => s.copyWith(
                                            searchQuery: '',
                                            lat: s.lat ??
                                                VungTauMapConstants.defaultLat,
                                            lng: s.lng ??
                                                VungTauMapConstants.defaultLng,
                                            radius: radius,
                                            clearLocationGroup: true,
                                            page: 1,
                                          ),
                                        );
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(
                    child: Divider(height: 1, color: AppColors.border),
                  ),

                  // Results Grid + Pagination
                  paginatedAsync.when(
                    data: (result) {
                      final villas = result.items;
                      final pagination = result.pagination;

                      if (villas.isEmpty) {
                        return SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 48),
                            child: AppEmptyView(
                              title: activeL10n.emptyList,
                              description: activeL10n.emptyListDesc,
                              actionText: activeL10n.ctaResetFilter,
                              onAction: () {
                                ref.read(villaFilterProvider.notifier).state =
                                    const VillaFilterState();
                              },
                            ),
                          ),
                        );
                      }

                      return SliverToBoxAdapter(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1200),
                            child: Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 16, 16, 32),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    activeL10n.searchFoundStaysCount(
                                      pagination.totalItems,
                                    ),
                                    style: AppTypography.cardTitle.copyWith(
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  LayoutBuilder(
                                    builder: (context, constraints) {
                                      // Giải thuật chia cột lưới đáp ứng theo chiều rộng vùng chứa (Responsive Grid Column Sizing):
                                      // Tự động chuyển đổi 3 cột (>= 960px), 2 cột (>= 620px) hoặc 1 cột trên thiết bị di động,
                                      // tính chính xác bề rộng mỗi thẻ cardW = (maxWidth - gap * (cols - 1)) / cols kèm hiệu ứng xuất hiện lệch pha.
                                      final cols = constraints.maxWidth >= 960
                                          ? 3
                                          : constraints.maxWidth >= 620
                                              ? 2
                                              : 1;
                                      const gap = 20.0;
                                      final cardW = (constraints.maxWidth -
                                              gap * (cols - 1)) /
                                          cols;
                                      return Wrap(
                                        spacing: gap,
                                        runSpacing: gap,
                                        children: List.generate(
                                          villas.length,
                                          (index) {
                                            final villa = villas[index];
                                            return SizedBox(
                                              width: cardW,
                                              child: PropertyCard(
                                                villa: villa,
                                                onTap: () => context.push(
                                                  '/villa/${villa.id}',
                                                  extra: villa,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      );
                                    },
                                  ),
                                  if (pagination.totalPages > 1) ...[
                                    const SizedBox(height: AppSpacing.s24),
                                    Center(
                                      child: Wrap(
                                        spacing: AppSpacing.s12,
                                        runSpacing: AppSpacing.s8,
                                        alignment: WrapAlignment.center,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          OutlinedButton(
                                            style: OutlinedButton.styleFrom(
                                              minimumSize: const Size(
                                                AppSpacing.touchTarget,
                                                AppSpacing.touchTarget,
                                              ),
                                              padding: EdgeInsets.zero,
                                              shape: const CircleBorder(),
                                              side: const BorderSide(
                                                color: AppColors.border,
                                              ),
                                            ),
                                            onPressed: pagination.hasPrev
                                                ? () {
                                                    ref
                                                        .read(
                                                          villaFilterProvider
                                                              .notifier,
                                                        )
                                                        .update(
                                                          (s) => s.copyWith(
                                                            page: s.page - 1,
                                                          ),
                                                        );
                                                  }
                                                : null,
                                            child: const Text('<'),
                                          ),
                                          Text(
                                            activeL10n.paginationPageOf(
                                              pagination.page,
                                              pagination.totalPages,
                                            ),
                                            style: AppTypography.bodyMedium
                                                .copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          OutlinedButton(
                                            style: OutlinedButton.styleFrom(
                                              minimumSize: const Size(
                                                AppSpacing.touchTarget,
                                                AppSpacing.touchTarget,
                                              ),
                                              padding: EdgeInsets.zero,
                                              shape: const CircleBorder(),
                                              side: const BorderSide(
                                                color: AppColors.border,
                                              ),
                                            ),
                                            onPressed: pagination.hasNext
                                                ? () {
                                                    ref
                                                        .read(
                                                          villaFilterProvider
                                                              .notifier,
                                                        )
                                                        .update(
                                                          (s) => s.copyWith(
                                                            page: s.page + 1,
                                                          ),
                                                        );
                                                  }
                                                : null,
                                            child: const Text('>'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    loading: () => SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (_, __) => const Padding(
                            padding: EdgeInsets.only(bottom: 20),
                            child: ShimmerPropertyCard(),
                          ),
                          childCount: 3,
                        ),
                      ),
                    ),
                    error: (err, _) => SliverToBoxAdapter(
                      child: AppErrorView(
                        message: err.toString(),
                        onRetry: () => ref.invalidate(villaPaginatedProvider),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
