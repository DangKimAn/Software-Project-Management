import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hotel_booking_flutter/app/di/providers.dart';
import 'package:hotel_booking_flutter/core/haptics/app_haptics.dart';
import 'package:hotel_booking_flutter/l10n/l10n.dart';
// CONFLICT-RESOLVED: Điều phối toàn bộ dữ liệu quản trị qua `AdminPortalViewModel` thay vì gọi trực tiếp Repository trên Screen (FLUTTER_RULES.md Mục 2).
import 'package:hotel_booking_flutter/features/admin/presentation/view_models/admin_portal_view_model.dart';
import 'package:hotel_booking_flutter/features/admin/domain/admin_status_helper.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/theme/admin_studio_tokens.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/widgets/admin_kyc_document_viewer.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/widgets/admin_payout_batch_panel.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/widgets/admin_reports_tab.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/widgets/admin_studio_widgets.dart';
import 'package:hotel_booking_flutter/features/auth/domain/entities/user.dart';
import 'package:hotel_booking_flutter/features/auth/presentation/view_models/auth_notifier.dart';
import 'package:hotel_booking_flutter/features/messages/presentation/screens/messages_screen.dart';
import 'package:hotel_booking_flutter/shared/animations/fade_slide_in.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_dialog.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_header.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_image.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_semantic_icons.dart';
import 'package:hotel_booking_flutter/app/theme/app_colors.dart';
import 'package:hotel_booking_flutter/app/theme/app_radii.dart';
import 'package:hotel_booking_flutter/app/theme/app_spacing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Mô hình cấu hình một mục điều hướng thanh bên của Cổng Quản trị viên (Admin Studio).
class AdminNavItem {
  const AdminNavItem({
    required this.id,
    required this.label,
    required this.route,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final String id;
  final String label;
  final String route;
  final IconData icon;
  final String title;
  final String subtitle;

  /// Phân giải nhãn điều hướng Admin theo ngôn ngữ hiện hành, giữ nguyên vẹn nhãn Tiếng Việt gốc khi `localeCode == 'vi'`.
  String localizedLabel(AppLocalizations l10n, String localeCode) {
    if (localeCode == 'vi') return label;
    switch (id) {
      case 'tong-quan':
        return l10n.adminTabOverview;
      case 'nguoi-dung':
        return l10n.adminTabUsers;
      case 'kiem-duyet':
        return l10n.adminTabModeration;
      case 'ho-so-host':
        return l10n.adminTabHostApplications;
      case 'phan-quyen':
        return l10n.adminTabRoles;
      case 'phi-nen-tang':
      case 'chi-tra':
        return l10n.adminTabFinance;
      case 'bao-cao':
        return localeCode == 'en' ? 'Reports' : '신고 관리';
      case 'nhat-ky':
        return localeCode == 'en' ? 'System Logs' : '시스템 로그';
      case 'tin-nhan':
        return l10n.navMessages;
      default:
        return label;
    }
  }
}

const List<AdminNavItem> kAdminNavItems = [
  AdminNavItem(
    id: 'tong-quan',
    label: 'Tổng quan',
    route: '/admin',
    icon: AppSemanticIcons.dashboard,
    title: 'Tổng quan Admin',
    subtitle: 'Dữ liệu tổng quan hệ thống và biểu đồ doanh thu.',
  ),
  AdminNavItem(
    id: 'nguoi-dung',
    label: 'Người dùng',
    route: '/admin/nguoi-dung',
    icon: LucideIcons.users,
    title: 'Quản lý người dùng',
    subtitle: 'Tìm kiếm, khóa/mở khóa và cập nhật vai trò người dùng.',
  ),
  AdminNavItem(
    id: 'kiem-duyet',
    label: 'Kiểm duyệt',
    route: '/admin/kiem-duyet',
    icon: LucideIcons.clipboardCheck,
    title: 'Kiểm duyệt bài đăng',
    subtitle: 'Duyệt hoặc từ chối listing đang chờ duyệt kèm phân tích ảnh AI.',
  ),
  AdminNavItem(
    id: 'ho-so-host',
    label: 'Hồ sơ đăng ký host',
    route: '/admin/ho-so-host',
    icon: AppSemanticIcons.hostApplications,
    title: 'Hồ sơ host',
    subtitle: 'Duyệt hồ sơ đăng ký chủ nhà và xác minh danh tính.',
  ),
  AdminNavItem(
    id: 'phan-quyen',
    label: 'Phân quyền',
    route: '/admin/phan-quyen',
    icon: LucideIcons.shield,
    title: 'Phân quyền hệ thống',
    subtitle: 'Cập nhật vai trò người dùng (Guest, Host, Admin).',
  ),
  AdminNavItem(
    id: 'phi-nen-tang',
    label: 'Phí nền tảng',
    route: '/admin/phi-nen-tang',
    icon: LucideIcons.badgePercent,
    title: 'Quản lý phí nền tảng',
    subtitle:
        'Áp dụng phí toàn sàn, thời gian thông báo 7 ngày và quản lý lịch sử.',
  ),
  AdminNavItem(
    id: 'chi-tra',
    label: 'Duyệt chi trả',
    route: '/admin/chi-tra',
    icon: LucideIcons.wallet,
    title: 'Duyệt chi trả & Hoàn tiền',
    subtitle:
        'Phê duyệt giải ngân Napas 24/7 cho Host rút tiền và Khách hoàn tiền.',
  ),
  AdminNavItem(
    id: 'bao-cao',
    label: 'Báo cáo vi phạm',
    route: '/admin/bao-cao',
    icon: LucideIcons.flag,
    title: 'Báo cáo vi phạm',
    subtitle:
        'Tiếp nhận, thẩm tra và xử lý báo cáo vi phạm từ Khách hàng & Chủ nhà.',
  ),
  AdminNavItem(
    id: 'nhat-ky',
    label: 'Nhật ký hệ thống',
    route: '/admin/nhat-ky',
    icon: LucideIcons.fileText,
    title: 'Nhật ký hệ thống',
    subtitle:
        'Theo dõi nhật ký quản trị (Audit), bảo mật và lịch sử gửi thông báo.',
  ),
  AdminNavItem(
    id: 'tin-nhan',
    label: 'Tin nhắn',
    route: '/admin/tin-nhan',
    icon: AppSemanticIcons.messageHost,
    title: 'Tin nhắn hỗ trợ',
    subtitle:
        'Trao đổi trực tiếp với Chủ nhà và Khách hàng trên toàn hệ thống.',
  ),
];

bool _isActorAdmin(User? actor) {
  if (actor == null) return false;
  if (actor.role.toLowerCase() == 'admin') return true;
  return actor.roles.any((r) => r.toLowerCase() == 'admin');
}

String _resolveAdminUserAvatarUrl(
  Map<String, dynamic> rawUser, {
  User? actor,
  String? userId,
}) {
  final resolvedId =
      (userId ?? '${rawUser['userId'] ?? rawUser['id'] ?? ''}').trim();
  final actorAvatar = actor?.avatarUrl?.trim() ?? '';
  if (actor != null &&
      resolvedId.isNotEmpty &&
      actor.id.trim() == resolvedId &&
      actorAvatar.isNotEmpty) {
    return actorAvatar;
  }
  final candidate =
      '${rawUser['avatarUrl'] ?? rawUser['avatar'] ?? rawUser['avatar_url'] ?? ''}'
          .trim();
  if (candidate == 'null' || candidate == '-') {
    return '';
  }
  return candidate;
}

double _responsivePagePadding(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  if (width < 380) return 12;
  if (width < 640) return 16;
  if (width >= 1360) return 36;
  if (width >= 1024) return 20;
  return 24;
}

EdgeInsets _studioScrollPadding(BuildContext context) {
  final pad = _responsivePagePadding(context);
  final isDesktop = MediaQuery.sizeOf(context).width >= 1024;
  return EdgeInsets.fromLTRB(pad, 10, pad, isDesktop ? pad + 24 : pad + 98);
}

final ButtonStyle _kPillOutlinedStyle = AdminStudioTokens.secondaryPillButton;
final ButtonStyle _kCirclePagerOutlinedStyle =
    AdminStudioTokens.circlePagerButton;
final ButtonStyle _kCompactPillOutlinedStyle =
    AdminStudioTokens.compactSecondaryPillButton;
final ButtonStyle _kCompactIconActionStyle =
    AdminStudioTokens.compactIconActionButton;
final ButtonStyle _kPillElevatedStyle = AdminStudioTokens.primaryPillButton;
final ButtonStyle _kCompactPillElevatedStyle =
    AdminStudioTokens.compactPrimaryPillButton;

InputDecoration _multilineInputDecoration({
  String? hintText,
  String? labelText,
  String? errorText,
}) {
  return AdminStudioTokens.multilineDecoration(
    hintText: hintText,
    labelText: labelText,
    errorText: errorText,
  );
}

class _AdminErrorBanner extends StatelessWidget {
  const _AdminErrorBanner({
    required this.message,
    this.isOffline = false,
    this.onRetry,
  });

  final String message;
  final bool isOffline;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: isOffline
              ? AdminStudioTokens.cardSurface
              : AdminStudioTokens.dangerTint,
          borderRadius: BorderRadius.circular(AdminStudioTokens.cardRadius),
          border: Border.all(
            color: isOffline
                ? AdminStudioTokens.warningInk.withValues(alpha: 0.45)
                : AdminStudioTokens.dangerInk.withValues(alpha: 0.35),
          ),
          boxShadow: AdminStudioTokens.cardShadow,
        ),
        child: Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: isOffline
                        ? AdminStudioTokens.warningTint
                        : Colors.white.withValues(alpha: 0.8),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Icon(
                      isOffline
                          ? LucideIcons.wifiOff
                          : AppSemanticIcons.errorAlert,
                      size: 15.5,
                      color: isOffline
                          ? AdminStudioTokens.warningInk
                          : AdminStudioTokens.dangerInk,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (isOffline)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            'Mất kết nối tới máy chủ',
                            style: AdminStudioTokens.cardTitle.copyWith(
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      Text(
                        message,
                        style: AdminStudioTokens.bodyRegular.copyWith(
                          fontSize: 13,
                          color: isOffline
                              ? AdminStudioTokens.inkSecondary
                              : AdminStudioTokens.dangerInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (onRetry != null)
              OutlinedButton.icon(
                style: _kPillOutlinedStyle,
                onPressed: onRetry,
                icon: const Icon(
                  AppSemanticIcons.retry,
                  size: 14,
                  color: AdminStudioTokens.iconInk,
                ),
                label: const Text('Thử lại'),
              ),
          ],
        ),
      ),
    );
  }
}

class _AdminPaginationBar extends StatelessWidget {
  const _AdminPaginationBar({
    required this.page,
    required this.totalPages,
    required this.total,
    required this.unitLabel,
    required this.loading,
    required this.onPrev,
    required this.onNext,
  });

  final int page;
  final int totalPages;
  final int total;
  final String unitLabel;
  final bool loading;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    if (total <= 0 && totalPages <= 1) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            totalPages > 1
                ? 'Trang $page/$totalPages · $total $unitLabel'
                : 'Tổng $total $unitLabel',
            style: AdminStudioTokens.metaCaption.copyWith(
              fontWeight: FontWeight.w500,
              color: AdminStudioTokens.inkSecondary,
            ),
          ),
          if (totalPages > 1)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Semantics(
                  button: true,
                  enabled: !loading && page > 1,
                  label: 'Trang trước',
                  child: Tooltip(
                    message: 'Trang trước',
                    child: OutlinedButton(
                      style: _kCirclePagerOutlinedStyle,
                      onPressed: loading || page <= 1 ? null : onPrev,
                      child: const Icon(
                        LucideIcons.chevronLeft,
                        size: 16,
                        color: AdminStudioTokens.iconInk,
                      ),
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  enabled: !loading && page < totalPages,
                  label: 'Trang sau',
                  child: Tooltip(
                    message: 'Trang sau',
                    child: OutlinedButton(
                      style: _kCirclePagerOutlinedStyle,
                      onPressed: loading || page >= totalPages ? null : onNext,
                      child: const Icon(
                        LucideIcons.chevronRight,
                        size: 16,
                        color: AdminStudioTokens.iconInk,
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Mô hình mục điều hướng thanh đáy rút gọn trên thiết bị di động của Cổng Quản trị viên.
class AdminBottomNavItem {
  const AdminBottomNavItem({
    required this.id,
    required this.label,
    required this.icon,
    this.route,
    this.isMenuTrigger = false,
  });

  final String id;
  final String label;
  final IconData icon;
  final String? route;
  final bool isMenuTrigger;
}

const List<AdminBottomNavItem> kAdminBottomNavItems = [
  AdminBottomNavItem(
    id: 'tong-quan',
    label: 'Tổng quan',
    route: '/admin',
    icon: AppSemanticIcons.dashboard,
  ),
  AdminBottomNavItem(
    id: 'nguoi-dung',
    label: 'Người dùng',
    route: '/admin/nguoi-dung',
    icon: LucideIcons.users,
  ),
  AdminBottomNavItem(
    id: 'kiem-duyet',
    label: 'Kiểm duyệt',
    route: '/admin/kiem-duyet',
    icon: LucideIcons.clipboardCheck,
  ),
  AdminBottomNavItem(
    id: 'ho-so-host',
    label: 'Hồ sơ',
    route: '/admin/ho-so-host',
    icon: AppSemanticIcons.hostApplications,
  ),
  AdminBottomNavItem(
    id: 'menu',
    label: 'Menu',
    icon: LucideIcons.menu,
    isMenuTrigger: true,
  ),
];

/// Màn hình trung tâm Cổng Quản trị viên điều phối toàn bộ phân hệ duyệt KYC, kiểm duyệt tin đăng AI Vision, đối soát chi trả Maker-Checker, phí nền tảng và báo cáo doanh thu.
class AdminPortalScreen extends ConsumerStatefulWidget {
  const AdminPortalScreen({
    super.key,
    required this.activeTab,
    this.initialConversationId,
  });

  final String activeTab;
  final String? initialConversationId;

  @override
  ConsumerState<AdminPortalScreen> createState() => _AdminPortalScreenState();
}

class _AdminPortalScreenState extends ConsumerState<AdminPortalScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _globalSearchController = TextEditingController();
  Timer? _globalSearchDebounce;
  late String _currentTab;
  String _globalSearchQuery = '';

  @override
  void initState() {
    super.initState();
    _currentTab = widget.activeTab;
  }

  @override
  void dispose() {
    _globalSearchDebounce?.cancel();
    _globalSearchController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AdminPortalScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeTab != widget.activeTab) {
      _currentTab = widget.activeTab;
    }
  }

  void _selectTab(BuildContext context, String tabId, String route) {
    if (_currentTab != tabId) {
      AppHaptics.selection();
      setState(() {
        _currentTab = tabId;
      });
    }
    if (GoRouter.maybeOf(context) != null) {
      context.go(route);
    }
  }

  void _navigateExternalRoute(BuildContext context, String route) {
    if (GoRouter.maybeOf(context) != null) {
      context.go(route);
    }
  }

  /// Xác nhận 2 bước trước khi đăng xuất khỏi Cổng Quản trị viên (`TC-065`).
  Future<void> _handleAdminLogout({required bool inDrawer}) async {
    final activeL10n = lookupAppLocalizations(
      Locale(ref.read(localeProvider)),
    );
    final confirmed = await AppDialog.show(
      context,
      title: activeL10n.settingsConfirmLogoutTitle,
      message: activeL10n.settingsConfirmLogout,
      confirmText: activeL10n.authLogout,
      cancelText: activeL10n.ctaCancel,
    );
    if (confirmed != true || !mounted) return;
    if (inDrawer) Navigator.of(context).pop();
    ref.read(notificationsProvider.notifier).clearForLogout();
    await ref.read(authNotifierProvider.notifier).logout();
    if (mounted) {
      _navigateExternalRoute(context, '/dang-nhap');
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 1024;
    final user = ref.watch(authNotifierProvider).valueOrNull;
    final activeMeta = kAdminNavItems.firstWhere(
      (item) => item.id == _currentTab,
      orElse: () => kAdminNavItems.first,
    );
    final rawAdminName = user?.fullName.trim() ?? '';
    final adminDisplayName = rawAdminName.isNotEmpty ? rawAdminName : 'Admin';

    Widget buildSidebarContent({bool inDrawer = false}) {
      return Container(
        width: inDrawer ? math.min(284, width * 0.86) : 272,
        color: AdminStudioTokens.groupSurface,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      if (inDrawer) Navigator.of(context).pop();
                      _selectTab(context, 'tong-quan', '/admin');
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: const BoxDecoration(
                              color: AdminStudioTokens.obsidian,
                              shape: BoxShape.circle,
                            ),
                            child: const Center(
                              child: AppBrandIcon.minhThanhLogo(
                                size: 19,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'The Palm Villa',
                                  overflow: TextOverflow.ellipsis,
                                  style: AdminStudioTokens.cardTitle.copyWith(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                const Text(
                                  'Admin Panel',
                                  style: AdminStudioTokens.metaCaption,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (inDrawer)
                  AdminStudioCircleButton(
                    icon: LucideIcons.x,
                    tooltip: 'Đóng menu điều hướng',
                    onTap: () => Navigator.of(context).pop(),
                  ),
              ],
            ),
            const SizedBox(height: 22),
            Expanded(
              child: ListView(
                children: kAdminNavItems.map((item) {
                  final selected = item.id == _currentTab;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(
                          AdminStudioTokens.pillRadius,
                        ),
                        onTap: () {
                          if (inDrawer) Navigator.of(context).pop();
                          _selectTab(context, item.id, item.route);
                        },
                        child: AnimatedContainer(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          constraints: const BoxConstraints(minHeight: 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 15,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? AdminStudioTokens.obsidian
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(
                              AdminStudioTokens.pillRadius,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                item.icon,
                                size: 17.5,
                                color: selected
                                    ? Colors.white
                                    : AdminStudioTokens.iconSecondary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  item.localizedLabel(
                                    lookupAppLocalizations(
                                      Locale(ref.watch(localeProvider)),
                                    ),
                                    ref.watch(localeProvider),
                                  ),
                                  style: AdminStudioTokens.pillText.copyWith(
                                    fontSize: 13.5,
                                    fontWeight: selected
                                        ? FontWeight.w500
                                        : FontWeight.w400,
                                    color: selected
                                        ? Colors.white
                                        : AdminStudioTokens.inkSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            AdminStudioInnerCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AdminStudioAvatar(
                        name: adminDisplayName,
                        imageUrl: user?.avatarUrl,
                        size: 38,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              adminDisplayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AdminStudioTokens.cardTitle.copyWith(
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              user?.email ?? 'admin@vungtaustay.com',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AdminStudioTokens.metaCaption,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      style: _kPillOutlinedStyle,
                      onPressed: () {
                        if (inDrawer) Navigator.of(context).pop();
                        _navigateExternalRoute(context, '/');
                      },
                      child: Wrap(
                        spacing: 8,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Icon(
                            AppSemanticIcons.home,
                            size: 15,
                            color: AdminStudioTokens.iconInk,
                          ),
                          Text(
                            ref.watch(localeProvider) == 'vi'
                                ? 'Về trang khách'
                                : lookupAppLocalizations(
                                    Locale(ref.watch(localeProvider)),
                                  ).ctaBackHome,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      style: _kPillOutlinedStyle,
                      onPressed: () => _handleAdminLogout(inDrawer: inDrawer),
                      child: Wrap(
                        spacing: 8,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Icon(
                            AppSemanticIcons.logout,
                            size: 15,
                            color: AdminStudioTokens.iconInk,
                          ),
                          Text(
                            lookupAppLocalizations(
                              Locale(ref.watch(localeProvider)),
                            ).authLogout,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final isOverview = _currentTab == 'tong-quan';

    if (isDesktop) {
      return _buildAdminBentoDesktopShell(
        context,
        user: user,
        width: width,
        adminDisplayName: adminDisplayName,
      );
    }

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: AdminStudioTokens.canvas,
      extendBody: !isDesktop && _currentTab != 'tin-nhan',
      drawer: Drawer(
        width: math.min(292, width * 0.88),
        backgroundColor: AdminStudioTokens.groupSurface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
        ),
        child: SafeArea(child: buildSidebarContent(inDrawer: true)),
      ),
      bottomNavigationBar: isDesktop ? null : _buildBottomNavBar(context),
      body: SafeArea(
        bottom: isDesktop,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isDesktop)
              Container(
                decoration: const BoxDecoration(
                  color: AdminStudioTokens.groupSurface,
                  border: Border(
                    right: BorderSide(
                      color: AdminStudioTokens.groupBorder,
                      width: 1.2,
                    ),
                  ),
                ),
                child: buildSidebarContent(),
              ),
            Expanded(
              child: Column(
                children: [
                  AdminFrostedSurface(
                    sigma: AdminStudioTokens.headerBlurSigma,
                    fillColor: AdminStudioTokens.frostedHeaderFill,
                    padding: EdgeInsets.fromLTRB(
                      width < 380 ? 12 : 20,
                      10,
                      width < 380 ? 8 : 14,
                      8,
                    ),
                    child: Row(
                      children: [
                        if (!isDesktop) ...[
                          Semantics(
                            button: true,
                            label: 'Về Tổng quan Admin',
                            child: Tooltip(
                              message: 'Tổng quan Admin',
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () =>
                                    _selectTab(context, 'tong-quan', '/admin'),
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Center(
                                    child: Container(
                                      width: 40,
                                      height: 40,
                                      decoration: const BoxDecoration(
                                        color: AdminStudioTokens.obsidian,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Center(
                                        child: AppBrandIcon.minhThanhLogo(
                                          size: 19,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 9),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                isOverview
                                    ? activeMeta.title
                                    : 'The Palm Villa · $adminDisplayName',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AdminStudioTokens.headerEyebrow,
                              ),
                              const SizedBox(height: 1),
                              Text(
                                isOverview
                                    ? 'Chào, $adminDisplayName'
                                    : activeMeta.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AdminStudioTokens.headerGreeting,
                              ),
                            ],
                          ),
                        ),
                        const NotificationBell(),
                        if (!isDesktop)
                          AdminStudioCircleButton(
                            icon: LucideIcons.menu,
                            tooltip: 'Mở menu điều hướng',
                            visualSize: 36,
                            iconSize: 17,
                            onTap: () =>
                                _scaffoldKey.currentState?.openDrawer(),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _buildActiveView(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNavBar(BuildContext context) {
    final isMenuTabActive = _currentTab == 'phan-quyen' ||
        _currentTab == 'phi-nen-tang' ||
        _currentTab == 'chi-tra' ||
        _currentTab == 'bao-cao' ||
        _currentTab == 'nhat-ky' ||
        _currentTab == 'tin-nhan';
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final showCompactCircleOnly = textScale > 1.45;

    return AdminFrostedSurface(
      key: const ValueKey('admin-bottom-nav-bar'),
      sigma: AdminStudioTokens.dockBlurSigma,
      fillColor: AdminStudioTokens.frostedDockFill,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AdminStudioTokens.dockRadius),
      ),
      border: const Border(
        top: BorderSide(color: AdminStudioTokens.frostedDockBorder, width: 1.0),
      ),
      boxShadow: AdminStudioTokens.dockShadow,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: kAdminBottomNavItems.map((item) {
                final isSelected = item.isMenuTrigger
                    ? isMenuTabActive
                    : _currentTab == item.id;
                return Expanded(
                  child: Semantics(
                    button: true,
                    selected: isSelected,
                    label: item.isMenuTrigger
                        ? 'Mở menu điều hướng Admin'
                        : item.label,
                    child: GestureDetector(
                      key: ValueKey('admin-bottom-nav-${item.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (item.isMenuTrigger) {
                          _scaffoldKey.currentState?.openDrawer();
                        } else if (item.route != null) {
                          _selectTab(context, item.id, item.route!);
                        }
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 52,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedContainer(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? AdminStudioTokens.obsidian
                                    : Colors.transparent,
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: Icon(
                                  item.icon,
                                  size: isSelected ? 18 : 19,
                                  color: isSelected
                                      ? Colors.white
                                      : AdminStudioTokens.iconSecondary,
                                ),
                              ),
                            ),
                            if (!showCompactCircleOnly) ...[
                              const SizedBox(height: 2),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                child: Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: AdminStudioTokens.metaCaption.copyWith(
                                    fontSize: 10.5,
                                    fontWeight: isSelected
                                        ? FontWeight.w500
                                        : FontWeight.w400,
                                    color: isSelected
                                        ? AdminStudioTokens.inkPrimary
                                        : AdminStudioTokens.inkMuted,
                                  ),
                                ),
                              ),
                            ] else
                              Offstage(
                                child: Text(item.label),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveView() {
    switch (_currentTab) {
      case 'nguoi-dung':
        return _AdminUsersTab(
          initialSearchQuery: _globalSearchQuery,
        );
      case 'kiem-duyet':
        return const _AdminModerationTab();
      case 'ho-so-host':
        return const _AdminHostApplicationsTab();
      case 'phan-quyen':
        return const _AdminRolesTab();
      case 'phi-nen-tang':
        return const _AdminPlatformFeeTab();
      case 'chi-tra':
        return const _AdminDisbursementsTab();
      case 'bao-cao':
        return const AdminReportsTab();
      case 'nhat-ky':
        return _AdminLogsTab(
          initialSearchQuery: _globalSearchQuery,
        );
      case 'tin-nhan':
        return _AdminMessagesTab(
          initialConversationId: widget.initialConversationId,
        );
      case 'tong-quan':
      default:
        return const _AdminOverviewTab();
    }
  }

  static const List<(String, String, String)> _bentoDesktopTabs = [
    ('tong-quan', 'Tổng quan', '/admin'),
    ('nguoi-dung', 'Người dùng', '/admin/nguoi-dung'),
    ('kiem-duyet', 'Bài đăng', '/admin/kiem-duyet'),
    ('ho-so-host', 'Hồ sơ chủ nhà', '/admin/ho-so-host'),
    ('phan-quyen', 'Phân quyền', '/admin/phan-quyen'),
    ('phi-nen-tang', 'Phí sàn', '/admin/phi-nen-tang'),
    ('chi-tra', 'Chi trả', '/admin/chi-tra'),
    ('bao-cao', 'Báo cáo', '/admin/bao-cao'),
    ('nhat-ky', 'Nhật ký', '/admin/nhat-ky'),
  ];

  String _formatBentoHeaderDate(DateTime date) {
    const weekdays = [
      'Thứ Hai',
      'Thứ Ba',
      'Thứ Tư',
      'Thứ Năm',
      'Thứ Sáu',
      'Thứ Bảy',
      'Chủ Nhật',
    ];
    final weekday = weekdays[(date.weekday - 1) % 7];
    return '$weekday, ${date.day} Tháng ${date.month}, ${date.year}';
  }

  Widget _buildAdminBentoDesktopShell(
    BuildContext context, {
    required User? user,
    required double width,
    required String adminDisplayName,
  }) {
    final horizontalPad = width >= 1360 ? 36.0 : 20.0;
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: AdminStudioTokens.bentoWhiteCanvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(horizontalPad, 18, horizontalPad, 0),
              child: Column(
                children: [
                  _buildAdminBentoTopBar(
                    context,
                    user: user,
                    adminDisplayName: adminDisplayName,
                  ),
                  const SizedBox(height: 14),
                  _buildAdminBentoSubBar(context),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _buildActiveView(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminBentoTopBar(
    BuildContext context, {
    required User? user,
    required String adminDisplayName,
  }) {
    final unreadMessages = ref.watch(conversationsListProvider).maybeWhen(
          data: (list) => list.fold<int>(0, (sum, c) => sum + c.unreadCount),
          orElse: () => 0,
        );
    final email = user?.email.trim() ?? '';
    final displayEmail = email.isNotEmpty ? email : 'admin@vungtaustay.com';

    return LayoutBuilder(
      builder: (context, constraints) {
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: math.max(constraints.maxWidth, 1260),
            child: Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _selectTab(context, 'tong-quan', '/admin'),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AdminStudioTokens.bentoSolidDark,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Center(
                          child: AppBrandIcon.minhThanhLogo(
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'The Palm Villa',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: AdminStudioTokens.bentoSolidDark,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AdminStudioTokens.bentoDivider,
                            width: 1.2,
                          ),
                        ),
                        child: const Text(
                          'Admin',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AdminStudioTokens.bentoNavInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AdminStudioTokens.bentoCardBorder,
                            width: 1,
                          ),
                          boxShadow: AdminStudioTokens.bentoCardShadow,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: _bentoDesktopTabs.map((tab) {
                            final (id, label, route) = tab;
                            final selected = _currentTab == id;
                            return Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 1),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => _selectTab(context, id, route),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? AdminStudioTokens.bentoSolidDark
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: selected
                                          ? Colors.white
                                          : AdminStudioTokens.bentoNavInk,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Tooltip(
                      message: 'Tin nhắn hỗ trợ',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () =>
                            _selectTab(context, 'tin-nhan', '/admin/tin-nhan'),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: _currentTab == 'tin-nhan'
                                ? AdminStudioTokens.bentoSolidDark
                                : Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AdminStudioTokens.bentoCardBorder,
                              width: 1,
                            ),
                            boxShadow: AdminStudioTokens.bentoCardShadow,
                          ),
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.center,
                            children: [
                              Icon(
                                LucideIcons.messageSquare,
                                size: 17,
                                color: _currentTab == 'tin-nhan'
                                    ? Colors.white
                                    : AdminStudioTokens.bentoSolidDark,
                              ),
                              if (unreadMessages > 0)
                                Positioned(
                                  top: 6,
                                  right: 6,
                                  child: Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: AdminStudioTokens.bentoRoseCta,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const NotificationBell(),
                    const SizedBox(width: 8),
                    // Phương án A: Bấm vào Profile Pill mở PopupMenuButton thả xuống
                    PopupMenuButton<String>(
                      tooltip: 'Tài khoản Admin',
                      offset: const Offset(0, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: const BorderSide(
                          color: AdminStudioTokens.bentoCardBorder,
                        ),
                      ),
                      color: Colors.white,
                      elevation: 10,
                      onSelected: (value) {
                        switch (value) {
                          case 'logs':
                            _selectTab(context, 'nhat-ky', '/admin/nhat-ky');
                            break;
                          case 'roles':
                            _selectTab(
                                context, 'phan-quyen', '/admin/phan-quyen');
                            break;
                          case 'home':
                            _navigateExternalRoute(context, '/');
                            break;
                          case 'logout':
                            _handleAdminLogout(inDrawer: false);
                            break;
                        }
                      },
                      itemBuilder: (ctx) => [
                        PopupMenuItem<String>(
                          enabled: false,
                          child: Row(
                            children: [
                              AdminStudioAvatar(
                                name: adminDisplayName,
                                imageUrl: user?.avatarUrl,
                                size: 34,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      adminDisplayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AdminStudioTokens.bentoSolidDark,
                                      ),
                                    ),
                                    Text(
                                      displayEmail,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF6B7684),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              const AdminSolidBadge(
                                label: 'Admin',
                                backgroundColor:
                                    AdminStudioTokens.bentoSolidDark,
                                minWidth: 0,
                                padding: EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        const PopupMenuItem<String>(
                          value: 'logs',
                          child: Row(
                            children: [
                              Icon(LucideIcons.fileText,
                                  size: 16,
                                  color: AdminStudioTokens.bentoSolidDark),
                              SizedBox(width: 10),
                              Text(
                                'Nhật ký hệ thống',
                                style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuItem<String>(
                          value: 'roles',
                          child: Row(
                            children: [
                              Icon(LucideIcons.shieldCheck,
                                  size: 16,
                                  color: AdminStudioTokens.bentoSolidDark),
                              SizedBox(width: 10),
                              Text(
                                'Phân quyền hệ thống',
                                style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        const PopupMenuItem<String>(
                          value: 'home',
                          child: Row(
                            children: [
                              Icon(AppSemanticIcons.home,
                                  size: 16,
                                  color: AdminStudioTokens.bentoSolidDark),
                              SizedBox(width: 10),
                              Text(
                                'Về trang khách',
                                style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuItem<String>(
                          value: 'logout',
                          child: Row(
                            children: [
                              Icon(AppSemanticIcons.logout,
                                  size: 16,
                                  color: AdminStudioTokens.bentoRoseCta),
                              SizedBox(width: 10),
                              Text(
                                'Đăng xuất',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AdminStudioTokens.bentoRoseCta,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(5, 4, 8, 4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AdminStudioTokens.bentoCardBorder,
                            width: 1,
                          ),
                          boxShadow: AdminStudioTokens.bentoCardShadow,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AdminStudioAvatar(
                              name: adminDisplayName,
                              imageUrl: user?.avatarUrl,
                              size: 32,
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  adminDisplayName,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AdminStudioTokens.bentoSolidDark,
                                    height: 1.2,
                                  ),
                                ),
                                Text(
                                  displayEmail,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF6B7684),
                                    height: 1.25,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              LucideIcons.chevronDown,
                              size: 14,
                              color: Color(0xFF6B7684),
                            ),
                            const SizedBox(width: 2),
                            IconButton(
                              key: const Key('admin_portal_home_btn'),
                              icon: const Icon(
                                AppSemanticIcons.home,
                                size: 15,
                                color: Color(0xFF6B7684),
                              ),
                              tooltip: 'Về trang khách',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 26,
                                minHeight: 26,
                              ),
                              onPressed: () =>
                                  _navigateExternalRoute(context, '/'),
                            ),
                            IconButton(
                              key: const Key('admin_portal_logout_btn'),
                              icon: const Icon(
                                AppSemanticIcons.logout,
                                size: 15,
                                color: Color(0xFF6B7684),
                              ),
                              tooltip: 'Đăng xuất',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 26,
                                minHeight: 26,
                              ),
                              onPressed: () =>
                                  _handleAdminLogout(inDrawer: false),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAdminBentoSubBar(BuildContext context) {
    final dateText = _formatBentoHeaderDate(DateTime.now());
    return Row(
      children: [
        Text(
          dateText,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: AdminStudioTokens.bentoNavInk,
          ),
        ),
        const SizedBox(width: 14),
        Container(
          width: 1,
          height: 18,
          color: AdminStudioTokens.bentoDivider,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: AdminStudioTokens.bentoCardBorder,
                width: 1,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x050F172A),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.search,
                  size: 16,
                  color: Color(0xFF6B7684),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _globalSearchController,
                    onChanged: (value) {
                      _globalSearchDebounce?.cancel();
                      _globalSearchDebounce =
                          Timer(const Duration(milliseconds: 350), () {
                        if (!mounted) return;
                        setState(() => _globalSearchQuery = value.trim());
                      });
                    },
                    onSubmitted: (value) {
                      _globalSearchDebounce?.cancel();
                      final trimmed = value.trim();
                      setState(() => _globalSearchQuery = trimmed);
                      if (_currentTab == 'tong-quan' && trimmed.isNotEmpty) {
                        _selectTab(context, 'nguoi-dung', '/admin/nguoi-dung');
                      }
                    },
                    style: const TextStyle(
                      fontSize: 13,
                      color: AdminStudioTokens.bentoSolidDark,
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText:
                          'Tìm kiếm người dùng, villa, đơn đặt phòng hoặc khiếu nại...',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF6B7684),
                      ),
                    ),
                  ),
                ),
                if (_globalSearchQuery.isNotEmpty)
                  IconButton(
                    icon: const Icon(
                      LucideIcons.x,
                      size: 15,
                      color: Color(0xFF6B7684),
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 24,
                      minHeight: 24,
                    ),
                    onPressed: () {
                      _globalSearchController.clear();
                      setState(() => _globalSearchQuery = '');
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ── 1. TỔNG QUAN HỆ THỐNG (/admin) ──
class _AdminOverviewTab extends ConsumerStatefulWidget {
  const _AdminOverviewTab();

  @override
  ConsumerState<_AdminOverviewTab> createState() => _AdminOverviewTabState();
}

class _AdminOverviewTabState extends ConsumerState<_AdminOverviewTab> {
  AdminOverviewStats? _stats;
  bool _loading = true;
  String? _error;
  bool _isOffline = false;
  int _rangeDays = 30;
  String _group = 'day';
  bool _showFullRevenueSeries = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _isOffline = false;
    });
    try {
      final stats =
          await ref.read(adminPortalViewModelProvider).getOverviewStats(
                days: _rangeDays,
                group: _group,
              );
      if (!mounted) return;
      setState(() {
        _stats = stats;
        _loading = false;
        _isOffline = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stats = null;
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể tải tổng quan admin.',
        );
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    final revenueSubtitle = _loading || stats == null
        ? null
        : stats.pendingStayRevenue > 0
            ? 'Tạm giữ chờ ở: ${MoneyFormatter.formatVnd(stats.pendingStayRevenue.round(), fallback: '0 ₫')} (${stats.pendingStayBookingCount} đơn)'
            : 'Đơn đã hoàn tất lưu trú';
    final bookingsSubtitle = _loading || stats == null
        ? null
        : (stats.completedBookings > 0 || stats.paidBookings > 0)
            ? '${stats.completedBookings} hoàn tất · ${stats.paidBookings} chờ lưu trú'
            : stats.bookings > stats.successfulBookings
                ? 'Đã thanh toán / ${stats.bookings} đơn tạo'
                : 'Đơn đã thanh toán';
    final hostsSubtitle = _loading || stats == null
        ? null
        : stats.verifiedHosts > 0
            ? '${stats.verifiedHosts} đã xác minh'
            : 'Đang hoạt động';
    final activeListingsSubtitle = _loading || stats == null
        ? null
        : stats.listingsCreated > 0
            ? '+${stats.listingsCreated} mới trong kỳ'
            : 'Đang mở đặt phòng';

    final cards = [
      (
        label: 'Người dùng',
        value: _loading ? '...' : '${stats?.users ?? 0}',
        subtitle: null as String?,
        icon: LucideIcons.users,
        route: '/admin/nguoi-dung',
      ),
      (
        label: 'Chờ duyệt',
        value: _loading ? '...' : '${stats?.pendingListings ?? 0}',
        subtitle: null as String?,
        icon: LucideIcons.clock,
        route: '/admin/kiem-duyet',
      ),
      (
        label: 'Doanh thu thực nhận',
        value: _loading
            ? '...'
            : MoneyFormatter.formatVnd(
                (stats?.grossRevenue ?? 0).round(),
                fallback: '0 ₫',
              ),
        subtitle: revenueSubtitle,
        icon: AppSemanticIcons.revenue,
        route: null,
      ),
      (
        label: 'Đơn đặt thành công',
        value: _loading ? '...' : '${stats?.successfulBookings ?? 0}',
        subtitle: bookingsSubtitle,
        icon: AppSemanticIcons.bookings,
        route: null,
      ),
      (
        label: 'Chủ nhà',
        value: _loading ? '...' : '${stats?.hosts ?? 0}',
        subtitle: hostsSubtitle,
        icon: AppSemanticIcons.becomeHost,
        route: '/admin/ho-so-host',
      ),
      (
        label: 'Phòng hoạt động',
        value: _loading ? '...' : '${stats?.activeListings ?? 0}',
        subtitle: activeListingsSubtitle,
        icon: AppSemanticIcons.home,
        route: '/admin/kiem-duyet',
      ),
    ];

    final series = stats?.revenueSeries ?? const <AdminRevenuePoint>[];
    // Giải thuật hiển thị chuỗi doanh thu linh hoạt (`TC-087`):
    // Mặc định hiển thị 14 kỳ gần nhất theo thứ tự thời gian ASC để gọn giao diện, đồng thời cho phép mở rộng
    // toàn bộ chuỗi 30/90 ngày kèm dải cột cuộn ngang (`SingleChildScrollView`) không cắt bớt dữ liệu.
    // CONFLICT-RESOLVED: Giữ 14 kỳ doanh thu mới nhất theo thứ tự thời gian ASC mặc định và hỗ trợ xem toàn bộ 30/90 kỳ.
    final visibleSeries = _showFullRevenueSeries
        ? List<AdminRevenuePoint>.unmodifiable(series)
        : AdminStatusHelper.sliceLatestRevenueWindow(series, maxItems: 14);
    final maxRevenue = visibleSeries.fold<double>(
      0,
      (prev, item) => item.grossRevenue > prev ? item.grossRevenue : prev,
    );

    return SingleChildScrollView(
      padding: _studioScrollPadding(context),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, filterConstraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1);
                  final useSingleRow =
                      filterConstraints.maxWidth >= 560 && textScale <= 1.25;

                  final isDesktopOverview =
                      MediaQuery.sizeOf(context).width >= 1024;
                  final rangeBar = AdminStudioSegmentedBar<int>(
                    selectedValue: _rangeDays,
                    items: [
                      const AdminStudioSegmentItem(value: 7, label: '7 ngày'),
                      const AdminStudioSegmentItem(value: 30, label: '30 ngày'),
                      const AdminStudioSegmentItem(value: 90, label: '90 ngày'),
                      AdminStudioSegmentItem(
                        value: 0,
                        label:
                            isDesktopOverview ? 'Từ trước đến nay' : 'Tất cả',
                      ),
                    ],
                    onSelected: _loading
                        ? null
                        : (daysOption) {
                            if (_rangeDays == daysOption) return;
                            setState(() {
                              _rangeDays = daysOption;
                              _group = (daysOption == 0 || daysOption >= 90)
                                  ? 'month'
                                  : 'day';
                            });
                            _load();
                          },
                  );

                  final groupBar = AdminStudioSegmentedBar<String>(
                    selectedValue: _group,
                    items: const [
                      AdminStudioSegmentItem(
                        value: 'day',
                        label: 'Theo ngày',
                      ),
                      AdminStudioSegmentItem(
                        value: 'month',
                        label: 'Theo tháng',
                      ),
                    ],
                    onSelected: _loading
                        ? null
                        : (next) {
                            if (next == _group) return;
                            setState(() => _group = next);
                            _load();
                          },
                  );

                  if (MediaQuery.sizeOf(context).width >= 1024) {
                    return Align(
                      alignment: Alignment.centerRight,
                      child: SizedBox(
                        width: 440,
                        child: rangeBar,
                      ),
                    );
                  }

                  if (useSingleRow) {
                    return Row(
                      children: [
                        Expanded(flex: 3, child: rangeBar),
                        const SizedBox(width: 10),
                        Expanded(flex: 2, child: groupBar),
                      ],
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      rangeBar,
                      const SizedBox(height: 8),
                      groupBar,
                    ],
                  );
                },
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _AdminErrorBanner(
                  message: _error!,
                  isOffline: _isOffline,
                  onRetry: _loading ? null : _load,
                ),
              ],
              if (!_loading &&
                  _error == null &&
                  stats != null &&
                  !stats.hasAnyActivity) ...[
                const SizedBox(height: 12),
                AdminStudioInnerCard(
                  padding: const EdgeInsets.all(15),
                  child: Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: const BoxDecoration(
                          color: AdminStudioTokens.softCircle,
                          shape: BoxShape.circle,
                        ),
                        child: const Center(
                          child: Icon(
                            LucideIcons.clock,
                            size: 14,
                            color: AdminStudioTokens.iconMuted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Chưa có phát sinh dữ liệu trong kỳ báo cáo này.',
                          style: AdminStudioTokens.bodyRegular,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (MediaQuery.sizeOf(context).width >= 1024 &&
                  MediaQuery.textScalerOf(context).scale(1) <= 1.3)
                _buildDesktopBentoOverview(
                  context,
                  stats: stats,
                  series: series,
                  visibleSeries: visibleSeries,
                  maxRevenue: maxRevenue,
                )
              else ...[
                AdminStudioGroupCard(
                  title: 'Hoạt động hệ thống',
                  trailing: AdminStudioCircleButton(
                    icon: LucideIcons.ellipsis,
                    tooltip: 'Làm mới số liệu hoạt động',
                    visualSize: 34,
                    iconSize: 15,
                    onTap: _loading ? null : _load,
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final textScale =
                          MediaQuery.textScalerOf(context).scale(1);
                      final cols = constraints.maxWidth >= 860
                          ? 3
                          : (constraints.maxWidth >= 310 && textScale <= 1.28)
                              ? 2
                              : 1;
                      const gap = 10.0;
                      final itemWidth =
                          (constraints.maxWidth - (cols - 1) * gap) / cols;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: cards.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final card = entry.value;
                          return SizedBox(
                            width: itemWidth,
                            child: FadeSlideIn(
                              delay: Duration(milliseconds: idx * 25),
                              child: AdminStudioKpiCard(
                                label: card.label,
                                value: card.value,
                                subtitle: card.subtitle,
                                icon: card.icon,
                                onTap: card.route != null &&
                                        GoRouter.maybeOf(context) != null
                                    ? () => context.go(card.route!)
                                    : null,
                              ),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                AdminStudioGroupCard(
                  title: 'Biểu đồ doanh thu',
                  trailing: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (!_loading && series.length > 14)
                        OutlinedButton(
                          key:
                              const Key('admin_revenue_toggle_full_series_btn'),
                          style: _kCompactPillOutlinedStyle,
                          onPressed: () => setState(
                            () => _showFullRevenueSeries =
                                !_showFullRevenueSeries,
                          ),
                          child: Text(
                            _showFullRevenueSeries
                                ? 'Thu gọn 14 kỳ'
                                : 'Xem đủ ${series.length} kỳ',
                          ),
                        ),
                      if (!_loading && stats != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(
                              AdminStudioTokens.pillRadius,
                            ),
                            boxShadow: AdminStudioTokens.cardShadow,
                          ),
                          child: Text(
                            'Chủ nhà nhận: ${MoneyFormatter.formatVnd(stats.hostRevenue.round(), fallback: '0 ₫')}',
                            style: AdminStudioTokens.metaCaption.copyWith(
                              fontWeight: FontWeight.w500,
                              color: AdminStudioTokens.inkPrimary,
                            ),
                          ),
                        ),
                      Container(
                        width: 34,
                        height: 34,
                        decoration: const BoxDecoration(
                          color: AdminStudioTokens.obsidian,
                          shape: BoxShape.circle,
                        ),
                        child: const Center(
                          child: Icon(
                            AppSemanticIcons.revenue,
                            size: 15,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  child: _loading
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 32),
                          child: Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AdminStudioTokens.obsidian,
                              ),
                            ),
                          ),
                        )
                      : _error != null
                          ? const AdminStudioInnerCard(
                              padding: EdgeInsets.symmetric(
                                vertical: 22,
                                horizontal: 16,
                              ),
                              child: Text(
                                'Không thể hiển thị biểu đồ doanh thu do lỗi tải số liệu.',
                                textAlign: TextAlign.center,
                                style: AdminStudioTokens.cardSubtitle,
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (stats != null &&
                                    stats.pendingStayRevenue > 0)
                                  AdminStudioInnerCard(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 11,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Padding(
                                          padding: EdgeInsets.only(top: 2),
                                          child: Icon(
                                            LucideIcons.clock,
                                            size: 15,
                                            color: AdminStudioTokens.iconInk,
                                          ),
                                        ),
                                        const SizedBox(width: 9),
                                        Expanded(
                                          child: Text(
                                            'Tiền chờ lưu trú (tạm giữ): ${MoneyFormatter.formatVnd(stats.pendingStayRevenue.round(), fallback: '0 ₫')} · ${stats.pendingStayBookingCount} đơn chưa check-out (Chủ nhà dự kiến: ${MoneyFormatter.formatVnd(stats.pendingStayHostRevenue.round(), fallback: '0 ₫')})',
                                            style: AdminStudioTokens.metaCaption
                                                .copyWith(
                                              color:
                                                  AdminStudioTokens.inkPrimary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (series.isEmpty)
                                  const AdminStudioInnerCard(
                                    padding: EdgeInsets.symmetric(
                                      vertical: 26,
                                      horizontal: 16,
                                    ),
                                    child: Text(
                                      'Chưa có dữ liệu chuỗi doanh thu trong khoảng thời gian đã chọn.',
                                      textAlign: TextAlign.center,
                                      style: AdminStudioTokens.cardSubtitle,
                                    ),
                                  )
                                else
                                  LayoutBuilder(
                                    builder: (context, chartConstraints) {
                                      final textScale =
                                          MediaQuery.textScalerOf(context)
                                              .scale(1);
                                      final compactChart =
                                          chartConstraints.maxWidth < 460 ||
                                              textScale > 1.25;
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          if (_showFullRevenueSeries &&
                                              visibleSeries.length > 14)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 12,
                                              ),
                                              child: SingleChildScrollView(
                                                key: const Key(
                                                  'admin_revenue_horizontal_scroll',
                                                ),
                                                scrollDirection:
                                                    Axis.horizontal,
                                                child: Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.end,
                                                  children: visibleSeries.map((
                                                    pt,
                                                  ) {
                                                    final barRatio =
                                                        maxRevenue > 0
                                                            ? (pt.grossRevenue /
                                                                    maxRevenue)
                                                                .clamp(
                                                                    0.08, 1.0)
                                                            : 0.08;
                                                    final shortLabel = pt.period
                                                                .length >=
                                                            5
                                                        ? pt.period.substring(
                                                            pt.period.length -
                                                                5,
                                                          )
                                                        : pt.period;
                                                    return Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                        right: 8,
                                                      ),
                                                      child: SizedBox(
                                                        width: 44,
                                                        child: Column(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          children: [
                                                            Container(
                                                              height:
                                                                  96 * barRatio,
                                                              width: 22,
                                                              decoration:
                                                                  BoxDecoration(
                                                                color:
                                                                    AdminStudioTokens
                                                                        .obsidian,
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                  6,
                                                                ),
                                                              ),
                                                            ),
                                                            const SizedBox(
                                                              height: 4,
                                                            ),
                                                            Text(
                                                              shortLabel,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style:
                                                                  AdminStudioTokens
                                                                      .metaCaption
                                                                      .copyWith(
                                                                fontSize: 10,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    );
                                                  }).toList(),
                                                ),
                                              ),
                                            ),
                                          ...visibleSeries.map((point) {
                                            final ratio = maxRevenue > 0
                                                ? (point.grossRevenue /
                                                        maxRevenue)
                                                    .clamp(0.05, 1.0)
                                                : 0.05;
                                            final amountLabel =
                                                '${MoneyFormatter.formatVnd(point.grossRevenue.round(), fallback: '0 ₫')} (${point.bookingCount} đơn)';
                                            return AdminStudioInnerCard(
                                              margin: const EdgeInsets.only(
                                                  bottom: 8),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 14,
                                                vertical: 12,
                                              ),
                                              child: compactChart
                                                  ? Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Wrap(
                                                          spacing: 8,
                                                          runSpacing: 4,
                                                          alignment:
                                                              WrapAlignment
                                                                  .spaceBetween,
                                                          crossAxisAlignment:
                                                              WrapCrossAlignment
                                                                  .center,
                                                          children: [
                                                            Row(
                                                              mainAxisSize:
                                                                  MainAxisSize
                                                                      .min,
                                                              children: [
                                                                const Icon(
                                                                  LucideIcons
                                                                      .calendar,
                                                                  size: 13,
                                                                  color: AdminStudioTokens
                                                                      .iconMuted,
                                                                ),
                                                                const SizedBox(
                                                                  width: 6,
                                                                ),
                                                                Text(
                                                                  point.period,
                                                                  style: AdminStudioTokens
                                                                      .metaCaption,
                                                                ),
                                                              ],
                                                            ),
                                                            Text(
                                                              amountLabel,
                                                              style:
                                                                  AdminStudioTokens
                                                                      .pillText
                                                                      .copyWith(
                                                                fontSize: 12.5,
                                                                color: AdminStudioTokens
                                                                    .inkPrimary,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                        const SizedBox(
                                                            height: 8),
                                                        ClipRRect(
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(
                                                            AdminStudioTokens
                                                                .pillRadius,
                                                          ),
                                                          child: Container(
                                                            height: 7,
                                                            color:
                                                                AdminStudioTokens
                                                                    .softCircle,
                                                            alignment: Alignment
                                                                .centerLeft,
                                                            child:
                                                                FractionallySizedBox(
                                                              widthFactor:
                                                                  ratio,
                                                              child: Container(
                                                                height: 7,
                                                                decoration:
                                                                    BoxDecoration(
                                                                  color: AdminStudioTokens
                                                                      .obsidian,
                                                                  borderRadius:
                                                                      BorderRadius
                                                                          .circular(
                                                                    AdminStudioTokens
                                                                        .pillRadius,
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    )
                                                  : Row(
                                                      children: [
                                                        SizedBox(
                                                          width: 102,
                                                          child: Row(
                                                            children: [
                                                              const Icon(
                                                                LucideIcons
                                                                    .calendar,
                                                                size: 13,
                                                                color: AdminStudioTokens
                                                                    .iconMuted,
                                                              ),
                                                              const SizedBox(
                                                                width: 6,
                                                              ),
                                                              Expanded(
                                                                child: Text(
                                                                  point.period,
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                  style: AdminStudioTokens
                                                                      .metaCaption,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        Expanded(
                                                          child: ClipRRect(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                              AdminStudioTokens
                                                                  .pillRadius,
                                                            ),
                                                            child: Container(
                                                              height: 8,
                                                              color:
                                                                  AdminStudioTokens
                                                                      .softCircle,
                                                              alignment: Alignment
                                                                  .centerLeft,
                                                              child:
                                                                  FractionallySizedBox(
                                                                widthFactor:
                                                                    ratio,
                                                                child:
                                                                    Container(
                                                                  height: 8,
                                                                  decoration:
                                                                      BoxDecoration(
                                                                    color: AdminStudioTokens
                                                                        .obsidian,
                                                                    borderRadius:
                                                                        BorderRadius
                                                                            .circular(
                                                                      AdminStudioTokens
                                                                          .pillRadius,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                            width: 12),
                                                        SizedBox(
                                                          width: 156,
                                                          child: Text(
                                                            amountLabel,
                                                            textAlign:
                                                                TextAlign.right,
                                                            style:
                                                                AdminStudioTokens
                                                                    .pillText
                                                                    .copyWith(
                                                              fontSize: 12,
                                                              color:
                                                                  AdminStudioTokens
                                                                      .inkPrimary,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                            );
                                          }),
                                        ],
                                      );
                                    },
                                  ),
                              ],
                            ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopBentoOverview(
    BuildContext context, {
    required AdminOverviewStats? stats,
    required List<AdminRevenuePoint> series,
    required List<AdminRevenuePoint> visibleSeries,
    required double maxRevenue,
  }) {
    final grossRevenue = MoneyFormatter.formatVnd(
      (stats?.grossRevenue ?? 0).round(),
      fallback: '0 ₫',
    );
    final pendingStayRevenue = MoneyFormatter.formatVnd(
      (stats?.pendingStayRevenue ?? 0).round(),
      fallback: '0 ₫',
    );
    final totalBookings = stats?.bookings ?? 0;
    final successBookings = stats?.successfulBookings ?? 0;
    // Không bịa KPI 96% hay 98.4% khi hệ thống chưa có đơn đặt hoặc tin đăng.
    final successRate = totalBookings > 0
        ? ((successBookings / totalBookings) * 100).clamp(0, 100).round()
        : 0;
    final totalReviewPool =
        (stats?.activeListings ?? 0) + (stats?.pendingListings ?? 0);
    final approvalRateText = (stats != null && totalReviewPool > 0)
        ? '${((stats.activeListings / totalReviewPool) * 100).toStringAsFixed(1)}%'
        : '—';

    void goRoute(String route) {
      if (GoRouter.maybeOf(context) != null) {
        context.go(route);
      }
    }

    Widget progressMetricCard({
      required String title,
      required String value,
      required String badge,
      required double progress,
      String? subtitle,
    }) {
      return AdminBentoCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF4B5563),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: AdminStudioTokens.bentoSoftPanel,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AdminStudioTokens.bentoSolidDark,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _loading ? '...' : value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: AdminStudioTokens.bentoSolidDark,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AdminStudioTokens.bentoSolidEmerald,
                ),
              ),
            ],
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                height: 6,
                color: const Color(0xFFE5E7EB),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progress.clamp(0.08, 1.0),
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(
                      color: AdminStudioTokens.bentoSolidDark,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget softStatBox(String label, String value) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AdminStudioTokens.bentoSoftPanel,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF4B5563),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              _loading ? '...' : value,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AdminStudioTokens.bentoSolidDark,
              ),
            ),
          ],
        ),
      );
    }

    Widget queueActionCard({
      required IconData icon,
      required String title,
      required String subtitle,
      required String primaryLabel,
      required VoidCallback onPrimary,
      String? secondaryLabel,
      VoidCallback? onSecondary,
      String? amountLabel,
    }) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AdminStudioTokens.bentoSoftPanel,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AdminStudioTokens.bentoCardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: AdminStudioTokens.bentoCardBorder),
                  ),
                  child: Icon(
                    icon,
                    size: 18,
                    color: AdminStudioTokens.bentoSolidDark,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AdminStudioTokens.bentoSolidDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF6B7684),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (amountLabel != null) ...[
                  Expanded(
                    child: Text(
                      amountLabel,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AdminStudioTokens.bentoSolidDark,
                      ),
                    ),
                  ),
                ] else
                  const Spacer(),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AdminStudioTokens.bentoSolidDark,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    minimumSize: const Size(0, 30),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: onPrimary,
                  child: Text(primaryLabel),
                ),
                if (secondaryLabel != null && onSecondary != null) ...[
                  const SizedBox(width: 6),
                  OutlinedButton(
                    style: _kCompactPillOutlinedStyle,
                    onPressed: onSecondary,
                    child: Text(secondaryLabel),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    }

    // Vertical bar chart points (preserving all period labels for tests)
    final chartPoints = visibleSeries.length > 8
        ? visibleSeries.sublist(visibleSeries.length - 8)
        : visibleSeries;
    int peakIndex = -1;
    double peakVal = -1;
    for (var i = 0; i < chartPoints.length; i++) {
      if (chartPoints[i].grossRevenue > peakVal) {
        peakVal = chartPoints[i].grossRevenue;
        peakIndex = i;
      }
    }

    final isWideMonitor = MediaQuery.sizeOf(context).width >= 1400;
    final leftCol = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'NGƯỜI DÙNG',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF6B7684),
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _loading ? '...' : '${stats?.users ?? 0}',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: AdminStudioTokens.bentoSolidDark,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'CHỜ DUYỆT',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF6B7684),
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _loading ? '...' : '${stats?.pendingListings ?? 0}',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: AdminStudioTokens.bentoSolidDark,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        progressMetricCard(
          title: 'Đơn đặt thành công',
          value: '$successBookings',
          badge: '$successRate%',
          progress: successRate / 100,
        ),
        const SizedBox(height: 12),
        progressMetricCard(
          title: 'Doanh thu thực nhận',
          value: grossRevenue,
          badge: 'Phí sàn',
          progress: 0.78,
          subtitle: (stats != null && stats.pendingStayRevenue > 0)
              ? 'Tạm giữ chờ ở: $pendingStayRevenue (${stats.pendingStayBookingCount} đơn)'
              : null,
        ),
        const SizedBox(height: 12),
        AdminBentoCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Doanh thu hệ thống',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AdminStudioTokens.bentoSolidDark,
                      ),
                    ),
                  ),
                  if (!_loading && series.length > 14) ...[
                    const SizedBox(width: 6),
                    OutlinedButton(
                      key: const Key('admin_revenue_toggle_full_series_btn'),
                      style: _kCompactPillOutlinedStyle,
                      onPressed: () => setState(
                        () => _showFullRevenueSeries = !_showFullRevenueSeries,
                      ),
                      child: Text(
                        _showFullRevenueSeries ? 'Thu gọn' : 'Xem đủ',
                      ),
                    ),
                  ],
                ],
              ),
              if (stats != null && stats.pendingStayRevenue > 0) ...[
                const SizedBox(height: 6),
                Text(
                  'Tiền chờ lưu trú (tạm giữ): $pendingStayRevenue',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF6B7684),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (_loading)
                const SizedBox(
                  height: 110,
                  child: Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AdminStudioTokens.obsidian,
                    ),
                  ),
                )
              else if (visibleSeries.isEmpty)
                const SizedBox(
                  height: 90,
                  child: Center(
                    child: Text(
                      'Chưa có dữ liệu doanh thu.',
                      style: AdminStudioTokens.cardSubtitle,
                    ),
                  ),
                )
              else
                SizedBox(
                  height: 150,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: visibleSeries.length > 10
                            ? visibleSeries.length * 36.0
                            : 240.0,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: List.generate(visibleSeries.length, (idx) {
                          final pt = visibleSeries[idx];
                          final ratio = maxRevenue > 0
                              ? (pt.grossRevenue / maxRevenue).clamp(0.14, 1.0)
                              : 0.14;
                          final isPeak = idx ==
                                  visibleSeries
                                      .indexOf(chartPoints[peakIndex]) &&
                              peakVal > 0;
                          return SizedBox(
                            width: visibleSeries.length > 10 ? 36 : 30,
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 2),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (isPeak)
                                    Container(
                                      margin: const EdgeInsets.only(bottom: 4),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AdminStudioTokens.bentoSolidDark,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: const FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          'Peak',
                                          style: TextStyle(
                                            fontSize: 10,
                                            height: 1.2,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  Container(
                                    height: 80,
                                    width: 14,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF3F4F6),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    alignment: Alignment.bottomCenter,
                                    child: FractionallySizedBox(
                                      heightFactor: ratio,
                                      child: Container(
                                        width: 14,
                                        decoration: BoxDecoration(
                                          color:
                                              AdminStudioTokens.bentoSolidDark,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      pt.period.length >= 5
                                          ? pt.period
                                              .substring(pt.period.length - 5)
                                          : pt.period,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        height: 1.2,
                                        color: Color(0xFF6B7684),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                ),
              if (!_loading && visibleSeries.isNotEmpty) ...[
                const SizedBox(height: 10),
                ...visibleSeries.map((pt) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          pt.period,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF6B7684),
                          ),
                        ),
                        Text(
                          MoneyFormatter.formatVnd(
                            pt.grossRevenue.round(),
                            fallback: '0 ₫',
                          ),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AdminStudioTokens.bentoSolidDark,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ],
    );

    final centerCol = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminBentoCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Tình trạng hệ thống',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AdminStudioTokens.bentoSolidDark,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    flex: 5,
                    child: Container(
                      height: 214,
                      decoration: BoxDecoration(
                        color: AdminStudioTokens.bentoSoftPanel,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      padding: const EdgeInsets.all(16),
                      child: CustomPaint(
                        painter: _IsometricVillaPainter(),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    flex: 4,
                    child: Column(
                      children: [
                        softStatBox(
                          'Host hoạt động:',
                          '${stats?.hosts ?? 0}',
                        ),
                        const SizedBox(height: 10),
                        softStatBox(
                          'Villa đang mở:',
                          '${stats?.activeListings ?? 0}',
                        ),
                        const SizedBox(height: 10),
                        softStatBox(
                          'Tổng đơn đặt:',
                          '$totalBookings',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AdminBentoCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Hiệu suất & Kiểm duyệt',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AdminStudioTokens.bentoSolidDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Tỉ lệ duyệt đúng hạn',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF6B7684),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      approvalRateText,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: AdminStudioTokens.bentoSolidDark,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 56,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _SmoothSplinePainter(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: AdminBentoCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Tin nhắn & Báo cáo mới',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AdminStudioTokens.bentoSolidDark,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _overviewActivityRow(
                      icon: LucideIcons.flag,
                      title: 'Báo cáo vi phạm',
                      dotColor: AdminStudioTokens.bentoRoseCta,
                      onTap: () => goRoute('/admin/bao-cao'),
                    ),
                    const SizedBox(height: 10),
                    _overviewActivityRow(
                      icon: LucideIcons.userCheck,
                      title: 'Xác minh Host mới',
                      dotColor: AdminStudioTokens.bentoSolidEmerald,
                      onTap: () => goRoute('/admin/ho-so-host'),
                    ),
                    const SizedBox(height: 10),
                    _overviewActivityRow(
                      icon: LucideIcons.fileText,
                      title: 'Nhật ký hệ thống',
                      dotColor: const Color(0xFF9CA3AF),
                      onTap: () => goRoute('/admin/nhat-ky'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );

    final rightCol = AdminBentoCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Hàng chờ cần xử lý',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AdminStudioTokens.bentoSolidDark,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AdminStudioTokens.bentoSoftPanel,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'Mới nhất',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF4B5563),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          queueActionCard(
            icon: LucideIcons.building2,
            title: 'Bài đăng chờ duyệt',
            subtitle: '${stats?.pendingListings ?? 0} tin đăng cần kiểm tra',
            primaryLabel: 'Duyệt',
            onPrimary: () => goRoute('/admin/kiem-duyet'),
            secondaryLabel: 'Xem',
            onSecondary: () => goRoute('/admin/kiem-duyet'),
          ),
          const SizedBox(height: 12),
          queueActionCard(
            icon: LucideIcons.shieldCheck,
            title: 'Hồ sơ Host',
            subtitle: '${stats?.hosts ?? 0} chủ nhà · KYC & Giấy phép',
            primaryLabel: 'Duyệt',
            onPrimary: () => goRoute('/admin/ho-so-host'),
            secondaryLabel: 'Xem',
            onSecondary: () => goRoute('/admin/ho-so-host'),
          ),
          const SizedBox(height: 12),
          queueActionCard(
            icon: LucideIcons.creditCard,
            title: 'Chi trả Napas 24/7',
            subtitle: (stats != null && stats.pendingStayRevenue > 0)
                ? 'Tạm giữ chờ lưu trú: $pendingStayRevenue · Mở đối soát Maker-Checker'
                : 'Đối soát & giải ngân theo quy trình Maker-Checker',
            primaryLabel: 'Mở đối soát',
            onPrimary: () => goRoute('/admin/chi-tra'),
          ),
        ],
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isWideMonitor)
          Expanded(flex: 3, child: leftCol)
        else
          SizedBox(width: 290, child: leftCol),
        const SizedBox(width: 14),
        Expanded(flex: 5, child: centerCol),
        const SizedBox(width: 14),
        if (isWideMonitor)
          Expanded(flex: 3, child: rightCol)
        else
          SizedBox(width: 300, child: rightCol),
      ],
    );
  }

  Widget _overviewActivityRow({
    required IconData icon,
    required String title,
    required Color dotColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: const BoxDecoration(
                color: AdminStudioTokens.bentoSoftPanel,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 14,
                color: AdminStudioTokens.bentoSolidDark,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AdminStudioTokens.bentoSolidDark,
                ),
              ),
            ),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IsometricVillaPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = const Color(0xFF1F2937)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    final thinStroke = Paint()
      ..color = const Color(0xFF4B5563)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeJoin = StrokeJoin.round;

    final deckFill = Paint()
      ..color = const Color(0xFFEFF2F6)
      ..style = PaintingStyle.fill;

    final deckSideFill = Paint()
      ..color = const Color(0xFFD1D5DB)
      ..style = PaintingStyle.fill;

    final poolFill = Paint()
      ..color = const Color(0xFFBAE6FD)
      ..style = PaintingStyle.fill;

    final wallLight = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    final wallShade = Paint()
      ..color = const Color(0xFFE5E7EB)
      ..style = PaintingStyle.fill;

    final glassFill = Paint()
      ..color = const Color(0xFFDBEAFE)
      ..style = PaintingStyle.fill;

    final cx = size.width * 0.5;
    final cy = size.height * 0.56;

    // Isometric projection helper (dx, dy in model units -> screen offset)
    Offset iso(double x, double y, [double z = 0]) {
      return Offset(
        cx + (x - y) * 0.86,
        cy + (x + y) * 0.44 - z,
      );
    }

    void drawPoly(List<Offset> pts, Paint fill, [Paint? border]) {
      final path = Path()..addPolygon(pts, true);
      canvas.drawPath(path, fill);
      if (border != null) canvas.drawPath(path, border);
    }

    // 1. Base terrace platform
    drawPoly(
      [iso(-85, -55), iso(85, -55), iso(85, 65), iso(-85, 65)],
      deckFill,
      stroke,
    );
    drawPoly(
      [iso(-85, 65), iso(85, 65), iso(85, 65, -8), iso(-85, 65, -8)],
      deckSideFill,
      stroke,
    );
    drawPoly(
      [iso(85, -55), iso(85, 65), iso(85, 65, -8), iso(85, -55, -8)],
      wallShade,
      stroke,
    );

    // 2. Swimming pool on front-left deck
    drawPoly(
      [iso(-70, 5), iso(-10, 5), iso(-10, 52), iso(-70, 52)],
      poolFill,
      stroke,
    );
    // Water ripples
    canvas.drawLine(iso(-58, 18), iso(-32, 18), thinStroke);
    canvas.drawLine(iso(-50, 32), iso(-20, 32), thinStroke);
    canvas.drawLine(iso(-60, 42), iso(-36, 42), thinStroke);

    // 3. Two sun loungers beside the pool
    for (final lx in [8.0, 26.0]) {
      drawPoly(
        [
          iso(lx, 24, 3),
          iso(lx + 11, 24, 3),
          iso(lx + 11, 46, 3),
          iso(lx, 46, 3)
        ],
        wallLight,
        thinStroke,
      );
      drawPoly(
        [
          iso(lx, 24, 3),
          iso(lx + 11, 24, 3),
          iso(lx + 11, 30, 8),
          iso(lx, 30, 8)
        ],
        wallShade,
        thinStroke,
      );
    }

    // 4. Ground floor villa volume
    // Front-left wall
    drawPoly(
      [iso(-5, -45), iso(72, -45), iso(72, -45, 34), iso(-5, -45, 34)],
      wallLight,
    );
    // Front wall (facing +y)
    drawPoly(
      [iso(-5, 8), iso(72, 8), iso(72, 8, 34), iso(-5, 8, 34)],
      wallLight,
      stroke,
    );
    // Left wall (facing -x)
    drawPoly(
      [iso(-5, -45), iso(-5, 8), iso(-5, 8, 34), iso(-5, -45, 34)],
      wallShade,
      stroke,
    );
    // Right wall (facing +x)
    drawPoly(
      [iso(72, -45), iso(72, 8), iso(72, 8, 34), iso(72, -45, 34)],
      wallShade,
      stroke,
    );
    // Ground floor glass sliding doors
    drawPoly(
      [iso(6, 8, 2), iso(46, 8, 2), iso(46, 8, 26), iso(6, 8, 26)],
      glassFill,
      thinStroke,
    );
    canvas.drawLine(iso(26, 8, 2), iso(26, 8, 26), thinStroke);

    // 5. Second floor volume (offset back)
    // Front wall
    drawPoly(
      [iso(6, -12, 34), iso(72, -12, 34), iso(72, -12, 64), iso(6, -12, 64)],
      wallLight,
      stroke,
    );
    // Left wall
    drawPoly(
      [iso(6, -45, 34), iso(6, -12, 34), iso(6, -12, 64), iso(6, -45, 64)],
      wallShade,
      stroke,
    );
    // Right wall
    drawPoly(
      [iso(72, -45, 34), iso(72, -12, 34), iso(72, -12, 64), iso(72, -45, 64)],
      wallShade,
      stroke,
    );
    // Flat roof
    drawPoly(
      [iso(6, -45, 64), iso(72, -45, 64), iso(72, -12, 64), iso(6, -12, 64)],
      wallLight,
      stroke,
    );
    // Upper floor glass window
    drawPoly(
      [iso(18, -12, 40), iso(56, -12, 40), iso(56, -12, 58), iso(18, -12, 58)],
      glassFill,
      thinStroke,
    );
    canvas.drawLine(iso(37, -12, 40), iso(37, -12, 58), thinStroke);

    // 6. Upper terrace balcony & glass railing
    drawPoly(
      [iso(-5, -12, 34), iso(72, -12, 34), iso(72, 8, 34), iso(-5, 8, 34)],
      deckFill,
      stroke,
    );
    drawPoly(
      [iso(-5, 8, 34), iso(72, 8, 34), iso(72, 8, 42), iso(-5, 8, 42)],
      glassFill..color = const Color(0x88DBEAFE),
      thinStroke,
    );

    // 7. Palm tree on back-left corner
    final trunkBase = iso(-62, -26, 0);
    final trunkTop = iso(-58, -28, 44);
    canvas.drawLine(trunkBase, trunkTop, stroke..strokeWidth = 2.0);
    stroke.strokeWidth = 1.4;
    final leafPaint = Paint()
      ..color = const Color(0xFF059669)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    for (final d in const [
      Offset(-16, -4),
      Offset(-12, -12),
      Offset(0, -14),
      Offset(14, -10),
      Offset(16, -2),
    ]) {
      final path = Path()
        ..moveTo(trunkTop.dx, trunkTop.dy)
        ..quadraticBezierTo(
          trunkTop.dx + d.dx * 0.6,
          trunkTop.dy + d.dy - 6,
          trunkTop.dx + d.dx,
          trunkTop.dy + d.dy + 4,
        );
      canvas.drawPath(path, leafPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SmoothSplinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height * 0.85)
      ..cubicTo(
        size.width * 0.22,
        size.height * 0.85,
        size.width * 0.28,
        size.height * 0.42,
        size.width * 0.48,
        size.height * 0.55,
      )
      ..cubicTo(
        size.width * 0.65,
        size.height * 0.68,
        size.width * 0.72,
        size.height * 0.18,
        size.width,
        size.height * 0.14,
      );

    final paint = Paint()
      ..color = AdminStudioTokens.bentoSolidDark
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Tạo pill dropdown chọn vai trò (`Guest`, `Host`, `Admin`) kèm icon màu và dấu tích mục đang chọn.
Widget _buildAdminRoleDropdown({
  Key? key,
  required String selectedRole,
  required bool isChanged,
  required bool expandDropdown,
  required ValueChanged<String?>? onChanged,
}) {
  const roleOptions = [
    (
      value: 'guest',
      label: 'Guest',
      icon: LucideIcons.user,
      accent: AdminStudioTokens.bentoSolidSlate,
    ),
    (
      value: 'host',
      label: 'Host',
      icon: LucideIcons.building2,
      accent: AdminStudioTokens.bentoSolidEmerald,
    ),
    (
      value: 'admin',
      label: 'Admin',
      icon: LucideIcons.shieldCheck,
      accent: AdminStudioTokens.bentoSolidIndigo,
    ),
  ];

  return AdminStudioPillDropdown<String>(
    key: key,
    width: expandDropdown ? null : 168,
    minHeight: 40,
    fillColor: isChanged ? Colors.white : AdminStudioTokens.softCircle,
    boxShadow: isChanged ? AdminStudioTokens.cardShadow : null,
    border: Border.all(
      color: isChanged
          ? AdminStudioTokens.obsidian
          : AdminStudioTokens.bentoCardBorder,
      width: isChanged ? 1.2 : 1.0,
    ),
    textStyle: AdminStudioTokens.pillText.copyWith(
      color: AdminStudioTokens.inkPrimary,
      fontWeight: FontWeight.w500,
    ),
    value: selectedRole,
    selectedItemBuilder: (context) => [
      for (final option in roleOptions)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              option.icon,
              size: 15,
              color: option.accent,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                option.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
    ],
    items: [
      for (final option in roleOptions)
        DropdownMenuItem<String>(
          value: option.value,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 6,
            ),
            child: Row(
              children: [
                Icon(
                  option.icon,
                  size: 16,
                  color: option.accent,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AdminStudioTokens.pillText.copyWith(
                      color: AdminStudioTokens.inkPrimary,
                      fontWeight: option.value == selectedRole
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
                if (option.value == selectedRole) ...[
                  const SizedBox(width: 8),
                  const Icon(
                    LucideIcons.check,
                    size: 16,
                    color: AdminStudioTokens.obsidian,
                  ),
                ],
              ],
            ),
          ),
        ),
    ],
    onChanged: onChanged,
  );
}

// ── 2. QUẢN LÝ NGƯỜI DÙNG (/admin/nguoi-dung) ──
class _AdminUsersTab extends ConsumerStatefulWidget {
  const _AdminUsersTab({this.initialSearchQuery = ''});

  final String initialSearchQuery;

  @override
  ConsumerState<_AdminUsersTab> createState() => _AdminUsersTabState();
}

class _AdminUsersTabState extends ConsumerState<_AdminUsersTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;
  String _debouncedSearch = '';
  String _status = 'all';
  String _roleFilter = 'all';
  String _sortColumn = 'default';
  bool _sortAscending = true;
  int _page = 1;
  final int _limit = 20;
  int _total = 0;
  int _totalPages = 1;
  List<Map<String, dynamic>> _users = const [];
  bool _loading = true;
  String? _error;
  bool _isOffline = false;
  String? _actionUserId;

  @override
  void initState() {
    super.initState();
    if (widget.initialSearchQuery.trim().isNotEmpty) {
      _searchCtrl.text = widget.initialSearchQuery.trim();
      _debouncedSearch = widget.initialSearchQuery.trim();
    }
    _fetchUsers();
  }

  @override
  void didUpdateWidget(covariant _AdminUsersTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSearchQuery != widget.initialSearchQuery) {
      final next = widget.initialSearchQuery.trim();
      _searchCtrl.text = next;
      _debouncedSearch = next;
      _page = 1;
      _fetchUsers();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() {
        _debouncedSearch = value.trim();
        _page = 1;
      });
      _fetchUsers();
    });
  }

  Future<void> _fetchUsers({bool preserveError = false}) async {
    setState(() {
      _loading = true;
      if (!preserveError) {
        _error = null;
        _isOffline = false;
      }
    });
    try {
      final result =
          await ref.read(adminPortalViewModelProvider).getAdminUsersPaginated(
                page: _page,
                limit: _limit,
                search: _debouncedSearch,
                role: _roleFilter,
                status: _status,
              );
      if (!mounted) return;
      setState(() {
        _users = AdminModerationPolicy.sortAdminUsers(result.items);
        _page = result.page;
        _total = result.total;
        _totalPages = result.totalPages;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể tải danh sách người dùng.',
        );
        _loading = false;
      });
    }
  }

  Future<void> _toggleUserStatus(Map<String, dynamic> user) async {
    final userId = '${user['userId'] ?? user['id'] ?? ''}';
    if (userId.isEmpty) return;

    final currentActor = ref.read(authNotifierProvider).valueOrNull;
    if (!_isActorAdmin(currentActor)) {
      setState(() {
        _error =
            'Chỉ Quản trị viên (Admin) mới có quyền khóa hoặc mở khóa tài khoản.';
      });
      return;
    }
    if (currentActor != null && currentActor.id == userId) {
      setState(() {
        _error = 'Bạn không thể tự khóa tài khoản của chính mình.';
      });
      return;
    }

    // CONFLICT-RESOLVED: Phân tách chuẩn 4 trạng thái tài khoản (active / inactive / suspended|blocked|locked / deleted) thay vì gộp chung non-locked thành active.
    final statusInfo = AdminStatusHelper.classifyUserStatus(user['status']);
    if (!statusInfo.canToggleStatus || statusInfo.nextTargetStatus == null) {
      return;
    }
    final nextStatus = statusInfo.nextTargetStatus!;
    final displayName =
        '${user['fullName'] ?? user['name'] ?? user['email'] ?? '#$userId'}';
    final subtitleText = switch (statusInfo.kind) {
      AdminUserStatusKind.suspended =>
        'Kích hoạt lại tài khoản $displayName (#$userId)?',
      AdminUserStatusKind.inactive =>
        'Kích hoạt tài khoản $displayName (#$userId) sang trạng thái đang hoạt động?',
      AdminUserStatusKind.active ||
      AdminUserStatusKind.deleted =>
        'Tạm khóa (suspended) tài khoản $displayName (#$userId)?',
    };
    final noteHint = switch (statusInfo.kind) {
      AdminUserStatusKind.suspended => 'Ghi chú mở khóa (tùy chọn)...',
      AdminUserStatusKind.inactive =>
        'Ghi chú kích hoạt tài khoản (tùy chọn)...',
      AdminUserStatusKind.active ||
      AdminUserStatusKind.deleted =>
        'Lý do khóa tài khoản (ví dụ: vi phạm chính sách)...',
    };
    final successToast = switch (statusInfo.kind) {
      AdminUserStatusKind.suspended => 'Đã kích hoạt lại tài khoản #$userId.',
      AdminUserStatusKind.inactive => 'Đã kích hoạt tài khoản #$userId.',
      AdminUserStatusKind.active ||
      AdminUserStatusKind.deleted =>
        'Đã tạm khóa (suspended) tài khoản #$userId.',
    };
    final reasonCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppModal(
        title: statusInfo.confirmTitle ?? 'Xác nhận cập nhật trạng thái',
        subtitle: subtitleText,
        maxWidth: 460,
        actions: [
          OutlinedButton(
            style: _kPillOutlinedStyle,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            style: _kPillElevatedStyle,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(statusInfo.confirmCtaLabel ?? 'Xác nhận'),
          ),
        ],
        child: TextField(
          controller: reasonCtrl,
          maxLines: 2,
          decoration: _multilineInputDecoration(
            hintText: noteHint,
          ),
        ),
      ),
    );
    final reasonText = reasonCtrl.text.trim();
    reasonCtrl.dispose();

    if (confirmed != true) return;

    setState(() {
      _actionUserId = userId;
      _error = null;
      _isOffline = false;
    });
    try {
      await ref.read(adminPortalViewModelProvider).updateAdminUserStatus(
            userId,
            nextStatus,
            reason: reasonText.isEmpty ? null : reasonText,
          );
      if (!mounted) return;
      AppToast.show(
        context,
        successToast,
        type: AppToastType.success,
      );
      await _fetchUsers();
    } catch (e) {
      if (!mounted) return;
      final status = AdminPortalViewModel.extractStatusCode(e);
      final msg = AdminPortalViewModel.extractErrorMessage(
        e,
        'Không thể cập nhật trạng thái người dùng.',
      );
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = msg;
      });
      if (status == 409) {
        await _fetchUsers(preserveError: true);
      }
    } finally {
      if (mounted) setState(() => _actionUserId = null);
    }
  }

  Future<void> _openEditUserDialog(Map<String, dynamic> user) async {
    final userId = '${user['userId'] ?? user['id'] ?? ''}';
    if (userId.isEmpty) return;

    final currentActor = ref.read(authNotifierProvider).valueOrNull;
    if (!_isActorAdmin(currentActor)) {
      setState(() {
        _error =
            'Chỉ Quản trị viên (Admin) mới có quyền chỉnh sửa thông tin người dùng.';
      });
      return;
    }

    final nameCtrl = TextEditingController(
      text: '${user['fullName'] ?? user['name'] ?? ''}',
    );
    final phoneCtrl = TextEditingController(
      text: '${user['phone'] ?? ''}',
    );
    final initialRole = AdminModerationPolicy.resolvePrimaryRole(user);
    var selectedRole = initialRole;
    final isEditingSelf = currentActor != null && currentActor.id == userId;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AppModal(
          title: 'Cập nhật người dùng #$userId',
          subtitle: '${user['email'] ?? ''}',
          maxWidth: 460,
          actions: [
            OutlinedButton(
              style: _kPillOutlinedStyle,
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Hủy'),
            ),
            ElevatedButton(
              style: _kPillElevatedStyle,
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Lưu thay đổi'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: _multilineInputDecoration(labelText: 'Họ và tên'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phoneCtrl,
                decoration:
                    _multilineInputDecoration(labelText: 'Số điện thoại'),
              ),
              const SizedBox(height: 12),
              Text(
                'Vai trò',
                style: AdminStudioTokens.metaCaption.copyWith(
                  color: AdminStudioTokens.inkSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              _buildAdminRoleDropdown(
                key: const ValueKey('admin-user-edit-role-dropdown'),
                selectedRole: selectedRole,
                isChanged: selectedRole != initialRole,
                expandDropdown: true,
                onChanged: isEditingSelf
                    ? null
                    : (next) {
                        if (next == null) return;
                        setModalState(() => selectedRole = next);
                      },
              ),
              if (isEditingSelf) ...[
                const SizedBox(height: 6),
                Text(
                  'Không thể tự thay đổi vai trò Admin của chính mình.',
                  style: AdminStudioTokens.metaCaption.copyWith(
                    color: AdminStudioTokens.inkSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    final nextName = nameCtrl.text.trim();
    final nextPhone = phoneCtrl.text.trim();
    nameCtrl.dispose();
    phoneCtrl.dispose();

    if (confirmed != true) return;

    if (isEditingSelf && selectedRole != 'admin') {
      setState(() {
        _error = 'Bạn không thể tự hạ quyền Admin của chính mình.';
      });
      return;
    }

    setState(() {
      _actionUserId = userId;
      _error = null;
      _isOffline = false;
    });
    try {
      await ref.read(adminPortalViewModelProvider).updateAdminUser(userId, {
        if (nextName.isNotEmpty) 'fullName': nextName,
        'phone': nextPhone.isEmpty ? null : nextPhone,
        if (selectedRole != initialRole) 'role': selectedRole,
      });
      if (!mounted) return;
      AppToast.show(
        context,
        'Đã cập nhật thông tin người dùng #$userId.',
        type: AppToastType.success,
      );
      await _fetchUsers();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể cập nhật thông tin người dùng.',
        );
      });
    } finally {
      if (mounted) setState(() => _actionUserId = null);
    }
  }

  // Huy hiệu trạng thái nền đặc chữ trắng, không chấm tròn hiển thị, giữ key neo cho widget test.
  Widget _buildUserStatusBadge(
    AdminUserStatusClassification statusInfo, {
    required String userId,
  }) {
    final Color bg = switch (statusInfo.kind) {
      AdminUserStatusKind.active => AdminStudioTokens.bentoSolidEmerald,
      AdminUserStatusKind.inactive => AdminStudioTokens.bentoSolidAmber,
      AdminUserStatusKind.suspended => AdminStudioTokens.bentoRoseCta,
      AdminUserStatusKind.deleted => AdminStudioTokens.bentoSolidSlate,
    };
    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    return Row(
      key: ValueKey('admin-user-status-$userId'),
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.shrink(
          key: statusInfo.showsActiveDot
              ? ValueKey('admin-user-active-dot-$userId')
              : ValueKey('admin-user-nonactive-dot-$userId'),
        ),
        Flexible(
          child: AdminSolidBadge(
            label: statusInfo.badgeLabel,
            backgroundColor: bg,
            minWidth: (isDesktop && textScale <= 1.25) ? 92 : 0,
            padding: EdgeInsets.symmetric(
              horizontal: textScale > 1.3 ? 8 : 10,
              vertical: 4,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(authNotifierProvider).valueOrNull;
    final canManageUsers = _isActorAdmin(actor);

    return SingleChildScrollView(
      padding: _studioScrollPadding(context),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!canManageUsers)
                const Padding(
                  padding: EdgeInsets.only(bottom: 14),
                  child: AdminStudioInnerCard(
                    warningHighlight: true,
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'Chỉ Quản trị viên (Admin) mới có quyền chỉnh sửa hoặc khóa tài khoản người dùng.',
                      style: AdminStudioTokens.bodyRegular,
                    ),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _AdminErrorBanner(
                    message: _error!,
                    isOffline: _isOffline,
                    onRetry: _loading ? null : _fetchUsers,
                  ),
                ),
              if (MediaQuery.sizeOf(context).width < 1024) ...[
                AdminStudioGroupCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _searchCtrl,
                        onChanged: _onSearchChanged,
                        style: AdminStudioTokens.bodyRegular.copyWith(
                          color: AdminStudioTokens.inkPrimary,
                        ),
                        decoration: AdminStudioTokens.searchPillDecoration(
                          hintText: 'Tìm tên, email, SĐT...',
                          prefixIcon: LucideIcons.search,
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    _searchCtrl.clear();
                                    _onSearchChanged('');
                                  },
                                  child: const Icon(
                                    LucideIcons.x,
                                    size: 15,
                                    color: AdminStudioTokens.iconMuted,
                                  ),
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 8),
                      LayoutBuilder(
                        builder: (context, filterConstraints) {
                          final textScale =
                              MediaQuery.textScalerOf(context).scale(1);
                          final stackFilters =
                              filterConstraints.maxWidth < 290 ||
                                  textScale > 1.3;

                          Widget buildPillDropdown({
                            required String value,
                            required List<DropdownMenuItem<String>> items,
                            required ValueChanged<String?> onChanged,
                          }) {
                            return AdminStudioPillDropdown<String>(
                              value: value,
                              items: items,
                              onChanged: onChanged,
                            );
                          }

                          final roleDropdown = buildPillDropdown(
                            value: _roleFilter,
                            items: const [
                              DropdownMenuItem(
                                value: 'all',
                                child: Text(
                                  'Vai trò: Tất cả',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'guest',
                                child: Text(
                                  'Guest',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'host',
                                child: Text(
                                  'Host',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'admin',
                                child: Text(
                                  'Admin',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                            onChanged: (value) {
                              if (value == null) return;
                              setState(() {
                                _roleFilter = value;
                                _page = 1;
                              });
                              _fetchUsers();
                            },
                          );

                          final statusDropdown = buildPillDropdown(
                            value: _status,
                            items: const [
                              DropdownMenuItem(
                                value: 'all',
                                child: Text(
                                  'Trạng thái: Tất cả',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'active',
                                child: Text(
                                  'Đang hoạt động',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'suspended',
                                child: Text(
                                  'Tạm khóa',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'inactive',
                                child: Text(
                                  'Ngừng hoạt động',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                            onChanged: (value) {
                              if (value == null) return;
                              setState(() {
                                _status = value;
                                _page = 1;
                              });
                              _fetchUsers();
                            },
                          );

                          if (stackFilters) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                roleDropdown,
                                const SizedBox(height: 8),
                                statusDropdown,
                              ],
                            );
                          }

                          return Row(
                            children: [
                              Expanded(child: roleDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: statusDropdown),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (MediaQuery.sizeOf(context).width >= 1024 &&
                  MediaQuery.textScalerOf(context).scale(1) <= 1.3)
                _buildDesktopBentoUsersTable(
                  context,
                  actor: actor,
                  canManageUsers: canManageUsers,
                )
              else
                AdminStudioGroupCard(
                  title: 'Danh sách tài khoản',
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(
                        AdminStudioTokens.pillRadius,
                      ),
                    ),
                    child: Text(
                      '$_total người dùng',
                      style: AdminStudioTokens.metaCaption.copyWith(
                        fontWeight: FontWeight.w500,
                        color: AdminStudioTokens.inkPrimary,
                      ),
                    ),
                  ),
                  child: _loading
                      ? const Padding(
                          padding: EdgeInsets.all(36),
                          child: Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AdminStudioTokens.obsidian,
                              ),
                            ),
                          ),
                        )
                      : _users.isEmpty
                          ? const AdminStudioInnerCard(
                              padding: EdgeInsets.all(32),
                              child: Center(
                                child: Text(
                                  'Không có người dùng phù hợp.',
                                  style: AdminStudioTokens.cardSubtitle,
                                ),
                              ),
                            )
                          : Column(
                              children: AdminModerationPolicy.sortAdminUsers(
                                _users,
                              ).map((u) {
                                final userId =
                                    '${u['userId'] ?? u['id'] ?? ''}';
                                final name = AdminModerationPolicy
                                    .resolveUserDisplayName(
                                  u,
                                );
                                final avatarUrl = _resolveAdminUserAvatarUrl(
                                  u,
                                  actor: actor,
                                  userId: userId,
                                );
                                final rawEmail = '${u['email'] ?? ''}'.trim();
                                final email =
                                    rawEmail.isNotEmpty && rawEmail != '-'
                                        ? rawEmail
                                        : '';
                                final rawPhone = '${u['phone'] ?? ''}'.trim();
                                final hasPhone = rawPhone.isNotEmpty &&
                                    rawPhone != '-' &&
                                    rawPhone != 'null';
                                final contactLine = [
                                  if (email.isNotEmpty) email,
                                  if (hasPhone) rawPhone,
                                ].join(' · ');

                                final role =
                                    AdminModerationPolicy.resolvePrimaryRole(u);
                                // CONFLICT-RESOLVED: Hiển thị đúng nhãn & màu sắc theo từng trạng thái (active / inactive / suspended / deleted) và ẩn nút khóa trên tài khoản đã xóa.
                                final statusInfo =
                                    AdminStatusHelper.classifyUserStatus(
                                  u['status'],
                                );

                                final userHeader = Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    AdminStudioAvatar(
                                      name: name,
                                      imageUrl: avatarUrl,
                                      size: 40,
                                    ),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.center,
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: AdminStudioTokens
                                                      .cardTitle,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              ConstrainedBox(
                                                constraints:
                                                    const BoxConstraints(
                                                  maxWidth: 88,
                                                ),
                                                child: Text(
                                                  role,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: AdminStudioTokens
                                                      .cardSubtitle,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 5),
                                          _buildUserStatusBadge(
                                            statusInfo,
                                            userId: userId,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );

                                final canActOnUser =
                                    canManageUsers && _actionUserId != userId;
                                final canEditUser =
                                    canActOnUser && !statusInfo.isDeleted;
                                final statusActionIcon = statusInfo.isSuspended
                                    ? LucideIcons.lockOpen
                                    : statusInfo.isInactive
                                        ? LucideIcons.userCheck
                                        : LucideIcons.lock;
                                final actionButtons = Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    Semantics(
                                      button: true,
                                      enabled: canEditUser,
                                      label: 'Sửa',
                                      child: Tooltip(
                                        message: 'Sửa',
                                        child: OutlinedButton(
                                          key: ValueKey(
                                            'admin-user-edit-$userId',
                                          ),
                                          style: _kCompactIconActionStyle,
                                          onPressed: !canEditUser
                                              ? null
                                              : () => _openEditUserDialog(u),
                                          child: const Icon(
                                            LucideIcons.pencil,
                                            size: 15.5,
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (statusInfo.canToggleStatus &&
                                        statusInfo.actionLabel != null)
                                      Semantics(
                                        button: true,
                                        enabled: canActOnUser,
                                        label: statusInfo.actionLabel!,
                                        child: Tooltip(
                                          message: statusInfo.actionLabel!,
                                          child: OutlinedButton(
                                            key: ValueKey(
                                              'admin-user-lock-$userId',
                                            ),
                                            style: _kCompactIconActionStyle,
                                            onPressed: !canActOnUser
                                                ? null
                                                : () => _toggleUserStatus(u),
                                            child: Icon(
                                              statusActionIcon,
                                              size: 15.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                );

                                return AdminStudioInnerCard(
                                  key: ValueKey('admin-user-row-$userId'),
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(14),
                                  child: LayoutBuilder(
                                    builder: (context, rowConstraints) {
                                      final textScale =
                                          MediaQuery.textScalerOf(context)
                                              .scale(1);
                                      final isCompactRow =
                                          rowConstraints.maxWidth < 340 ||
                                              textScale > 1.25;
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          if (isCompactRow) ...[
                                            userHeader,
                                            const SizedBox(height: 10),
                                            actionButtons,
                                          ] else
                                            Row(
                                              children: [
                                                Expanded(child: userHeader),
                                                const SizedBox(width: 10),
                                                actionButtons,
                                              ],
                                            ),
                                          if (contactLine.isNotEmpty) ...[
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                const Icon(
                                                  LucideIcons.mail,
                                                  size: 13,
                                                  color: AdminStudioTokens
                                                      .iconMuted,
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    contactLine,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: AdminStudioTokens
                                                        .metaCaption,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ],
                                      );
                                    },
                                  ),
                                );
                              }).toList(),
                            ),
                ),
              const SizedBox(height: 14),
              _AdminPaginationBar(
                page: _page,
                totalPages: _totalPages,
                total: _total,
                unitLabel: 'người dùng',
                loading: _loading,
                onPrev: () {
                  setState(() => _page -= 1);
                  _fetchUsers();
                },
                onNext: () {
                  setState(() => _page += 1);
                  _fetchUsers();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _sortedUsers() {
    final base = List<Map<String, dynamic>>.from(
      AdminModerationPolicy.sortAdminUsers(_users),
    );
    if (_sortColumn == 'default') return base;
    base.sort((a, b) {
      int cmp;
      switch (_sortColumn) {
        case 'name':
          cmp = AdminModerationPolicy.resolveUserDisplayName(a)
              .toLowerCase()
              .compareTo(
                AdminModerationPolicy.resolveUserDisplayName(b).toLowerCase(),
              );
          break;
        case 'role':
          cmp = AdminModerationPolicy.resolvePrimaryRole(a)
              .toLowerCase()
              .compareTo(
                AdminModerationPolicy.resolvePrimaryRole(b).toLowerCase(),
              );
          break;
        case 'status':
          cmp = '${a['status'] ?? ''}'.toLowerCase().compareTo(
                '${b['status'] ?? ''}'.toLowerCase(),
              );
          break;
        case 'createdAt':
          cmp = '${a['createdAt'] ?? a['created_at'] ?? ''}'.compareTo(
            '${b['createdAt'] ?? b['created_at'] ?? ''}',
          );
          break;
        default:
          cmp = 0;
      }
      return _sortAscending ? cmp : -cmp;
    });
    return base;
  }

  void _toggleSortColumn(String col) {
    setState(() {
      if (_sortColumn == col) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = col;
        _sortAscending = true;
      }
    });
  }

  (String, Color) _roleBadgeMeta(String role) {
    switch (role.trim().toLowerCase()) {
      case 'host':
        return ('Host', AdminStudioTokens.bentoSolidIndigo);
      case 'admin':
        return ('Admin', AdminStudioTokens.bentoSolidDark);
      case 'guest':
      default:
        return ('Guest', AdminStudioTokens.bentoSolidSlate);
    }
  }

  String _formatJoinedDate(Map<String, dynamic> u) {
    final raw =
        '${u['createdAt'] ?? u['created_at'] ?? u['joinedAt'] ?? ''}'.trim();
    if (raw.isEmpty || raw == 'null') return '—';
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return raw;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year}';
  }

  Future<void> _openUserDetailDrawer(
    Map<String, dynamic> u, {
    required User? actor,
    required bool canEditUser,
  }) async {
    final userId = '${u['userId'] ?? u['id'] ?? ''}';
    final name = AdminModerationPolicy.resolveUserDisplayName(u);
    final email = '${u['email'] ?? '—'}';
    final phone = '${u['phone'] ?? '—'}';
    final role = AdminModerationPolicy.resolvePrimaryRole(u);
    final (roleLabel, roleBg) = _roleBadgeMeta(role);
    final statusInfo = AdminStatusHelper.classifyUserStatus(u['status']);
    final avatarUrl =
        _resolveAdminUserAvatarUrl(u, actor: actor, userId: userId);

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Đóng chi tiết người dùng',
      barrierColor: Colors.black38,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, __) {
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Colors.white,
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(28),
            ),
            elevation: 16,
            child: SizedBox(
              width: math.min(460, MediaQuery.sizeOf(ctx).width),
              height: double.infinity,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.s24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          AdminStudioAvatar(
                            name: name,
                            imageUrl: avatarUrl,
                            size: 48,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: AdminStudioTokens.bentoSolidDark,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  email,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF6B7684),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(LucideIcons.x, size: 18),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          AdminSolidBadge(
                            label: roleLabel,
                            backgroundColor: roleBg,
                            minWidth: 86,
                          ),
                          const SizedBox(width: 8),
                          _buildUserStatusBadge(statusInfo, userId: userId),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AdminStudioTokens.bentoSoftPanel,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: AdminStudioTokens.bentoCardBorder,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Thông tin tài khoản',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text('Mã người dùng: #$userId'),
                            const SizedBox(height: 4),
                            Text('Số điện thoại: $phone'),
                            const SizedBox(height: 4),
                            Text('Vai trò hiện tại: $roleLabel ($role)'),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          if (canEditUser)
                            Expanded(
                              child: OutlinedButton.icon(
                                style: _kPillOutlinedStyle,
                                onPressed: () {
                                  Navigator.of(ctx).pop();
                                  _openEditUserDialog(u);
                                },
                                icon: const Icon(LucideIcons.pencil, size: 15),
                                label: const Text('Chỉnh sửa'),
                              ),
                            ),
                          if (canEditUser) const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor:
                                    AdminStudioTokens.bentoSolidDark,
                                foregroundColor: Colors.white,
                                shape: const StadiumBorder(),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                              ),
                              onPressed: () => Navigator.of(ctx).pop(),
                              child: const Text('Đóng'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, anim, _, child) {
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
          child: child,
        );
      },
    );
  }

  Widget _buildDesktopBentoUsersTable(
    BuildContext context, {
    required User? actor,
    required bool canManageUsers,
  }) {
    final sorted = _sortedUsers();
    final roleTabs = [
      ('all', 'Tất cả'),
      ('guest', 'Khách'),
      ('host', 'Chủ nhà'),
      ('admin', 'Admin'),
    ];

    Widget sortHeader(String label, String colKey) {
      final active = _sortColumn == colKey;
      final arrowIcon = !active
          ? LucideIcons.arrowUpDown
          : (_sortAscending ? LucideIcons.arrowUp : LucideIcons.arrowDown);
      return InkWell(
        onTap: () => _toggleSortColumn(colKey),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: active
                      ? AdminStudioTokens.bentoSolidDark
                      : const Color(0xFF6B7684),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              arrowIcon,
              size: 13,
              color: active
                  ? AdminStudioTokens.bentoSolidDark
                  : const Color(0xFF6B7684),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Quản lý người dùng',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: AdminStudioTokens.bentoSolidDark,
              ),
            ),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 190),
                  child: AdminStudioPillDropdown<String>(
                    key: const ValueKey('admin-desktop-users-status-filter'),
                    value: _status,
                    items: const [
                      DropdownMenuItem(
                        value: 'all',
                        child: Text(
                          'Trạng thái: Tất cả',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'active',
                        child: Text('Đang hoạt động'),
                      ),
                      DropdownMenuItem(
                        value: 'suspended',
                        child: Text('Tạm khóa'),
                      ),
                      DropdownMenuItem(
                        value: 'inactive',
                        child: Text('Ngừng hoạt động'),
                      ),
                      DropdownMenuItem(
                        value: 'deleted',
                        child: Text('Đã xóa'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value == null || value == _status) return;
                      setState(() {
                        _status = value;
                        _page = 1;
                      });
                      _fetchUsers();
                    },
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: AdminStudioTokens.bentoCardBorder,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: roleTabs.map((t) {
                      final (id, label) = t;
                      final selected = _roleFilter == id;
                      return InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          setState(() {
                            _roleFilter = id;
                            _page = 1;
                          });
                          _fetchUsers();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? AdminStudioTokens.bentoSolidDark
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: selected
                                  ? Colors.white
                                  : AdminStudioTokens.bentoNavInk,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        AdminBentoCard(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 42),
                  child: Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AdminStudioTokens.obsidian,
                    ),
                  ),
                )
              else if (sorted.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(
                    child: Text(
                      'Không có người dùng phù hợp.',
                      style: AdminStudioTokens.cardSubtitle,
                    ),
                  ),
                )
              else ...[
                // Table Header
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: AdminStudioTokens.bentoCardBorder,
                        width: 1,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: sortHeader('Người dùng', 'name'),
                      ),
                      SizedBox(
                        width: 112,
                        child: sortHeader('Vai trò', 'role'),
                      ),
                      const SizedBox(width: 24),
                      SizedBox(
                        width: 148,
                        child: sortHeader('Trạng thái', 'status'),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        flex: 2,
                        child: sortHeader('Ngày tham gia', 'createdAt'),
                      ),
                      const SizedBox(
                        width: 220,
                        child: Text(
                          'Thao tác',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF6B7684),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Rows
                ...sorted.map((u) {
                  final userId = '${u['userId'] ?? u['id'] ?? ''}';
                  final name = AdminModerationPolicy.resolveUserDisplayName(u);
                  final avatarUrl = _resolveAdminUserAvatarUrl(
                    u,
                    actor: actor,
                    userId: userId,
                  );
                  final rawEmail = '${u['email'] ?? ''}'.trim();
                  final email =
                      rawEmail.isNotEmpty && rawEmail != '-' ? rawEmail : '';
                  final joinedDate = _formatJoinedDate(u);
                  final role = AdminModerationPolicy.resolvePrimaryRole(u);
                  final (roleLabel, roleBg) = _roleBadgeMeta(role);
                  final statusInfo =
                      AdminStatusHelper.classifyUserStatus(u['status']);
                  final canActOnUser =
                      canManageUsers && _actionUserId != userId;
                  final canEditUser = canActOnUser && !statusInfo.isDeleted;
                  final lockBg = statusInfo.isActive
                      ? AdminStudioTokens.bentoRoseCta
                      : AdminStudioTokens.bentoSolidDark;

                  return AnimatedContainer(
                    key: ValueKey('admin-user-row-$userId'),
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: _actionUserId == userId
                          ? const Color(0xFFFFF5F6)
                          : Colors.white,
                      border: const Border(
                        bottom: BorderSide(color: Color(0xFFF1F3F5), width: 1),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: Row(
                            children: [
                              AdminStudioAvatar(
                                name: name,
                                imageUrl: avatarUrl,
                                size: 38,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: AdminStudioTokens.bentoSolidDark,
                                      ),
                                    ),
                                    if (email.isNotEmpty)
                                      Text(
                                        email,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFF6B7684),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: 112,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: AdminSolidBadge(
                              label: roleLabel,
                              backgroundColor: roleBg,
                              minWidth: 86,
                            ),
                          ),
                        ),
                        const SizedBox(width: 24),
                        SizedBox(
                          width: 148,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _buildUserStatusBadge(
                              statusInfo,
                              userId: userId,
                            ),
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          flex: 2,
                          child: Text(
                            joinedDate,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF4B5563),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 220,
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              OutlinedButton(
                                key: ValueKey('admin-user-detail-$userId'),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor:
                                      AdminStudioTokens.bentoSolidDark,
                                  side: const BorderSide(
                                    color: AdminStudioTokens.bentoCardBorder,
                                  ),
                                  minimumSize: const Size(82, 34),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  shape: const StadiumBorder(),
                                  textStyle: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                onPressed: () => _openUserDetailDrawer(
                                  u,
                                  actor: actor,
                                  canEditUser: canEditUser,
                                ),
                                child: const Text('Chi tiết'),
                              ),
                              if (statusInfo.canToggleStatus &&
                                  statusInfo.actionLabel != null)
                                OutlinedButton(
                                  key: ValueKey('admin-user-lock-$userId'),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: lockBg,
                                    foregroundColor: Colors.white,
                                    disabledBackgroundColor:
                                        lockBg.withValues(alpha: 0.45),
                                    disabledForegroundColor: Colors.white70,
                                    side: BorderSide.none,
                                    minimumSize: const Size(92, 34),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 6,
                                    ),
                                    shape: const StadiumBorder(),
                                    textStyle: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  onPressed: !canActOnUser
                                      ? null
                                      : () => _toggleUserStatus(u),
                                  child: Text(statusInfo.actionLabel!),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ── 3. KIỂM DUYỆT BÀI ĐĂNG (/admin/kiem-duyet) ──
class _AdminModerationTab extends ConsumerStatefulWidget {
  const _AdminModerationTab();

  @override
  ConsumerState<_AdminModerationTab> createState() =>
      _AdminModerationTabState();
}

class _AdminModerationTabState extends ConsumerState<_AdminModerationTab> {
  List<Map<String, dynamic>> _listings = const [];
  String _statusFilter = 'pending_approval';
  int _page = 1;
  final int _limit = 20;
  int _total = 0;
  int _totalPages = 1;
  bool _loading = true;
  String? _processingId;
  bool _modalActionLoading = false;
  String? _error;
  bool _isOffline = false;
  final Set<String> _viewedListingIds = <String>{};
  Map<String, dynamic>? _selectedPreviewListing;
  final ScrollController _leftScrollCtrl = ScrollController();
  final ScrollController _rightScrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _fetchPending();
  }

  @override
  void dispose() {
    _leftScrollCtrl.dispose();
    _rightScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchPending({bool preserveError = false}) async {
    setState(() {
      _loading = true;
      if (!preserveError) {
        _error = null;
        _isOffline = false;
      }
    });
    try {
      final paginated = await ref
          .read(adminPortalViewModelProvider)
          .getAdminListingsPaginated(
            status: _statusFilter,
            page: _page,
            limit: _limit,
          );
      if (!mounted) return;
      setState(() {
        _listings = paginated.items;
        _page = paginated.page;
        _total = paginated.total;
        _totalPages = paginated.totalPages;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể tải bài chờ duyệt.',
        );
        _loading = false;
      });
    }
  }

  String _extractCoverImage(Map<String, dynamic> listing) {
    final direct =
        listing['coverImageUrl'] ?? listing['imageUrl'] ?? listing['image_url'];
    if (direct is String && direct.trim().isNotEmpty) return direct.trim();
    if (listing['images'] is List && (listing['images'] as List).isNotEmpty) {
      final first = (listing['images'] as List).first;
      if (first is Map) {
        return '${first['url'] ?? first['imageUrl'] ?? first['image_url'] ?? ''}';
      }
      if (first is String) return first;
    }
    return '';
  }

  Future<void> _viewDetail(String listingId) async {
    setState(() {
      _modalActionLoading = true;
      _error = null;
      _isOffline = false;
    });
    try {
      final detail = await ref
          .read(adminPortalViewModelProvider)
          .getAdminListingDetail(listingId);
      if (!mounted) return;
      setState(() {
        _viewedListingIds.add(listingId);
        _modalActionLoading = false;
      });
      await _showListingDetailDialog(listingId, detail);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không tải được chi tiết căn.',
        );
        _modalActionLoading = false;
      });
    }
  }

  Future<void> _handleApprove(String listingId) async {
    final actor = ref.read(authNotifierProvider).valueOrNull;
    if (!_isActorAdmin(actor)) {
      setState(() {
        _error = 'Bạn không có quyền kiểm duyệt bài đăng (403).';
      });
      return;
    }

    if (!_viewedListingIds.contains(listingId)) {
      setState(() {
        _error = 'Vui lòng xem chi tiết căn trước khi duyệt.';
      });
      return;
    }
    if (_processingId == listingId || _modalActionLoading) return;

    setState(() {
      _processingId = listingId;
      _modalActionLoading = true;
      _error = null;
      _isOffline = false;
    });
    try {
      await ref.read(adminPortalViewModelProvider).approveListing(listingId);
      if (!mounted) return;
      AppToast.show(
        context,
        'Đã phê duyệt bài đăng #$listingId.',
        type: AppToastType.success,
      );
      await _fetchPending();
    } catch (e) {
      if (!mounted) return;
      final statusCode = AdminPortalViewModel.extractStatusCode(e);
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error =
            AdminPortalViewModel.extractErrorMessage(e, 'Duyệt căn thất bại.');
      });
      if (statusCode == 409) {
        await _fetchPending(preserveError: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _processingId = null;
          _modalActionLoading = false;
        });
      }
    }
  }

  Future<void> _openRejectDialog(Map<String, dynamic> listing) async {
    final actor = ref.read(authNotifierProvider).valueOrNull;
    if (!_isActorAdmin(actor)) {
      setState(() {
        _error = 'Bạn không có quyền kiểm duyệt bài đăng (403).';
      });
      return;
    }

    final listingId = '${listing['listingId'] ?? listing['id'] ?? ''}';
    if (!_viewedListingIds.contains(listingId)) {
      setState(() {
        _error = 'Vui lòng xem chi tiết căn trước khi từ chối.';
      });
      return;
    }

    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppModal(
        title: 'Từ chối căn',
        subtitle: 'Nhập lý do từ chối để host biết cần chỉnh sửa gì.',
        maxWidth: 480,
        actions: [
          OutlinedButton(
            style: _kPillOutlinedStyle,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            style: _kPillElevatedStyle,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Xác nhận từ chối'),
          ),
        ],
        child: TextField(
          controller: reasonCtrl,
          maxLines: 4,
          decoration: _multilineInputDecoration(
            hintText:
                'Ví dụ: Ảnh chưa rõ, thiếu thông tin địa chỉ, giá chưa hợp lệ...',
          ),
        ),
      ),
    );

    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();

    if (confirmed != true) return;
    if (reason.isEmpty) {
      setState(() => _error = 'Vui lòng nhập lý do từ chối.');
      return;
    }

    setState(() {
      _processingId = listingId;
      _modalActionLoading = true;
      _error = null;
      _isOffline = false;
    });
    try {
      await ref
          .read(adminPortalViewModelProvider)
          .rejectListing(listingId, reason);
      if (!mounted) return;
      AppToast.show(
        context,
        'Đã từ chối bài đăng #$listingId.',
        type: AppToastType.info,
      );
      await _fetchPending();
    } catch (e) {
      if (!mounted) return;
      final statusCode = AdminPortalViewModel.extractStatusCode(e);
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Từ chối căn thất bại.',
        );
      });
      if (statusCode == 409) {
        await _fetchPending(preserveError: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _processingId = null;
          _modalActionLoading = false;
        });
      }
    }
  }

  List<String> _parseStringList(dynamic raw) {
    if (raw is List) {
      return raw.map((e) => '$e'.trim()).where((s) => s.isNotEmpty).toList();
    }
    return const [];
  }

  String _formatAiConfidence(dynamic raw) {
    if (raw == null) return '-';
    final value = double.tryParse('$raw');
    if (value == null) return '$raw';
    final pct = value <= 1.0 ? (value * 100).round() : value.round();
    return '$pct%';
  }

  Future<void> _showListingDetailDialog(
    String listingId,
    Map<String, dynamic> initialDetail,
  ) async {
    Map<String, dynamic> currentDetail = initialDetail;
    bool reanalyzingAll = false;
    String? reanalyzingImageId;
    String? modalFeedback;
    bool modalFeedbackIsError = false;
    final actor = ref.read(authNotifierProvider).valueOrNull;
    final canAnalyzeAi = _isActorAdmin(actor);
    final canModerate = _isActorAdmin(actor);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final host = currentDetail['host'] is Map
              ? Map<String, dynamic>.from(currentDetail['host'] as Map)
              : const <String, dynamic>{};
          final rules = currentDetail['rules'] is Map
              ? Map<String, dynamic>.from(currentDetail['rules'] as Map)
              : const <String, dynamic>{};
          final images = currentDetail['images'] is List
              ? (currentDetail['images'] as List)
              : const <dynamic>[];
          final amenities = currentDetail['amenities'] is List
              ? (currentDetail['amenities'] as List)
              : const <dynamic>[];

          Future<void> handleReanalyzeAll() async {
            if (!canAnalyzeAi) {
              setModalState(() {
                modalFeedback =
                    'Chỉ Quản trị viên (Admin) mới có quyền chạy lại phân tích AI.';
                modalFeedbackIsError = true;
              });
              return;
            }
            setModalState(() {
              reanalyzingAll = true;
              modalFeedback = null;
            });
            try {
              await ref
                  .read(adminPortalViewModelProvider)
                  .analyzeAllListingImages(listingId, force: true);
              final refreshed = await ref
                  .read(adminPortalViewModelProvider)
                  .getAdminListingDetail(listingId);
              setModalState(() {
                currentDetail = refreshed;
                reanalyzingAll = false;
                modalFeedback = 'Đã phân tích lại AI toàn bộ ảnh của căn.';
                modalFeedbackIsError = false;
              });
            } catch (e) {
              setModalState(() {
                reanalyzingAll = false;
                modalFeedback = AdminPortalViewModel.extractErrorMessage(
                  e,
                  'Dịch vụ phân tích ảnh AI hiện không khả dụng.',
                );
                modalFeedbackIsError = true;
              });
            }
          }

          Future<void> handleReanalyzeSingle(String imageId) async {
            if (imageId.isEmpty) return;
            if (!canAnalyzeAi) {
              setModalState(() {
                modalFeedback =
                    'Chỉ Quản trị viên (Admin) mới có quyền chạy lại phân tích AI.';
                modalFeedbackIsError = true;
              });
              return;
            }
            setModalState(() {
              reanalyzingImageId = imageId;
              modalFeedback = null;
            });
            try {
              await ref
                  .read(adminPortalViewModelProvider)
                  .reanalyzeListingImage(imageId);
              final refreshed = await ref
                  .read(adminPortalViewModelProvider)
                  .getAdminListingDetail(listingId);
              setModalState(() {
                currentDetail = refreshed;
                reanalyzingImageId = null;
                modalFeedback = 'Đã phân tích lại AI cho ảnh #$imageId.';
                modalFeedbackIsError = false;
              });
            } catch (e) {
              setModalState(() {
                reanalyzingImageId = null;
                modalFeedback = AdminPortalViewModel.extractErrorMessage(
                  e,
                  'Không thể phân tích lại AI cho ảnh #$imageId.',
                );
                modalFeedbackIsError = true;
              });
            }
          }

          final viewInsets = MediaQuery.viewInsetsOf(ctx);

          return Dialog(
            backgroundColor: AdminStudioTokens.groupSurface,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius:
                  BorderRadius.circular(AdminStudioTokens.modalRadius),
            ),
            insetPadding: EdgeInsets.fromLTRB(
              12,
              16,
              12,
              math.max(16, viewInsets.bottom + 12),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880, maxHeight: 760),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 620),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${currentDetail['title'] ?? 'Chi tiết bài đăng'}',
                                style: AdminStudioTokens.headerGreeting,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                [
                                  currentDetail['addressLine'],
                                  currentDetail['ward'],
                                  currentDetail['district'],
                                  currentDetail['city'],
                                ]
                                    .where(
                                      (e) =>
                                          e != null && '$e'.trim().isNotEmpty,
                                    )
                                    .join(', '),
                                style: AdminStudioTokens.cardSubtitle,
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton(
                          style: _kPillOutlinedStyle,
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Đóng'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (modalFeedback != null)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: modalFeedbackIsError
                              ? AdminStudioTokens.dangerTint
                              : AdminStudioTokens.successTint,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          modalFeedback!,
                          style: AdminStudioTokens.bodyRegular.copyWith(
                            fontWeight: FontWeight.w500,
                            color: modalFeedbackIsError
                                ? AdminStudioTokens.dangerInk
                                : AdminStudioTokens.successInk,
                          ),
                        ),
                      ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (ctx, bodyConstraints) {
                          final infoWidth = bodyConstraints.maxWidth >= 780
                              ? (bodyConstraints.maxWidth - 14) / 2
                              : bodyConstraints.maxWidth;
                          final imageCardWidth = bodyConstraints.maxWidth >= 560
                              ? 260.0
                              : bodyConstraints.maxWidth;

                          return SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 14,
                                  runSpacing: 14,
                                  children: [
                                    SizedBox(
                                      width: infoWidth,
                                      child: AdminStudioInnerCard(
                                        padding: const EdgeInsets.all(15),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'Thông tin host',
                                              style:
                                                  AdminStudioTokens.cardTitle,
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              'Họ tên: ${host['fullName'] ?? 'Chưa có'}',
                                              style:
                                                  AdminStudioTokens.bodyRegular,
                                            ),
                                            Text(
                                              'Email: ${host['email'] ?? 'Chưa có'}',
                                              style:
                                                  AdminStudioTokens.bodyRegular,
                                            ),
                                            Text(
                                              'SĐT: ${host['phone'] ?? 'Chưa có'}',
                                              style:
                                                  AdminStudioTokens.bodyRegular,
                                            ),
                                            Text(
                                              'Xác minh host: ${host['isHostVerified'] == true ? 'Đã xác minh' : 'Chưa xác minh'}',
                                              style:
                                                  AdminStudioTokens.bodyRegular,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      width: infoWidth,
                                      child: AdminStudioInnerCard(
                                        padding: const EdgeInsets.all(15),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'Giá & sức chứa',
                                              style:
                                                  AdminStudioTokens.cardTitle,
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              'Giá thường: ${MoneyFormatter.formatVnd((double.tryParse('${currentDetail['basePrice'] ?? 0}') ?? 0).round(), fallback: '0 ₫')}',
                                              style:
                                                  AdminStudioTokens.bodyRegular,
                                            ),
                                            Text(
                                              'Giá cuối tuần: ${MoneyFormatter.formatVnd((double.tryParse('${currentDetail['weekendPrice'] ?? 0}') ?? 0).round(), fallback: '0 ₫')}',
                                              style:
                                                  AdminStudioTokens.bodyRegular,
                                            ),
                                            Text(
                                              'Phí dọn dẹp: ${MoneyFormatter.formatVnd((double.tryParse('${currentDetail['cleaningFee'] ?? 0}') ?? 0).round(), fallback: '0 ₫')}',
                                              style:
                                                  AdminStudioTokens.bodyRegular,
                                            ),
                                            Text(
                                              'Khách tối đa: ${currentDetail['maxGuests'] ?? 0} · Phòng ngủ: ${currentDetail['bedrooms'] ?? 0} · Giường: ${currentDetail['beds'] ?? 0} · Phòng tắm: ${currentDetail['bathrooms'] ?? 0}',
                                              style:
                                                  AdminStudioTokens.bodyRegular,
                                            ),
                                            if (currentDetail['latitude'] !=
                                                    null &&
                                                currentDetail['longitude'] !=
                                                    null)
                                              Text(
                                                'Tọa độ GPS: ${currentDetail['latitude']}, ${currentDetail['longitude']}',
                                                style: AdminStudioTokens
                                                    .bodyRegular,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                AdminStudioInnerCard(
                                  padding: const EdgeInsets.all(15),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Mô tả',
                                        style: AdminStudioTokens.cardTitle,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '${currentDetail['description'] ?? 'Chưa có mô tả'}',
                                        style: AdminStudioTokens.bodyRegular,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    const Text(
                                      'Ảnh căn & AI Image Analysis',
                                      style: AdminStudioTokens.sectionTitle,
                                    ),
                                    OutlinedButton.icon(
                                      style: _kPillOutlinedStyle,
                                      onPressed: reanalyzingAll || !canAnalyzeAi
                                          ? null
                                          : handleReanalyzeAll,
                                      icon: const Icon(
                                        LucideIcons.refreshCw,
                                        size: 14,
                                        color: AdminStudioTokens.iconInk,
                                      ),
                                      label: Text(
                                        reanalyzingAll
                                            ? 'Đang phân tích AI...'
                                            : 'Phân tích lại AI toàn bộ ảnh',
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                if (images.isEmpty)
                                  const Text(
                                    'Căn chưa có ảnh đính kèm.',
                                    style: AdminStudioTokens.cardSubtitle,
                                  )
                                else
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 12,
                                    children: images.map((rawImg) {
                                      final img = rawImg is Map
                                          ? Map<String, dynamic>.from(rawImg)
                                          : <String, dynamic>{'url': '$rawImg'};
                                      final url =
                                          '${img['url'] ?? img['imageUrl'] ?? img['image_url'] ?? ''}';
                                      final imageId =
                                          '${img['imageId'] ?? img['id'] ?? img['listingImageId'] ?? ''}';
                                      final aiStatus =
                                          '${img['aiAnalysisStatus'] ?? 'pending'}';
                                      final aiImageType =
                                          '${img['aiImageType'] ?? img['displayTitle'] ?? ''}';
                                      final aiConfidence = _formatAiConfidence(
                                        img['aiConfidence'],
                                      );
                                      final sceneTags = _parseStringList(
                                        img['aiSceneTags'],
                                      );
                                      final amenityTags = _parseStringList(
                                        img['aiAmenityTags'],
                                      );
                                      final warnings = _parseStringList(
                                        img['aiQualityWarnings'],
                                      );
                                      final aiError =
                                          '${img['aiErrorMessage'] ?? ''}'
                                              .trim();
                                      final allLabels = [
                                        ...sceneTags,
                                        ...amenityTags,
                                      ];

                                      return SizedBox(
                                        width: imageCardWidth,
                                        child: AdminStudioInnerCard(
                                          warningHighlight:
                                              warnings.isNotEmpty ||
                                                  aiError.isNotEmpty,
                                          padding: const EdgeInsets.all(12),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              if (url.isNotEmpty)
                                                ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                  child: AppImage(
                                                    imageUrl: url,
                                                    width: imageCardWidth - 24,
                                                    height: 140,
                                                  ),
                                                ),
                                              const SizedBox(height: 8),
                                              Wrap(
                                                spacing: 8,
                                                runSpacing: 4,
                                                alignment:
                                                    WrapAlignment.spaceBetween,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 8,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: aiStatus ==
                                                              'completed'
                                                          ? AdminStudioTokens
                                                              .successTint
                                                          : aiStatus == 'failed'
                                                              ? AdminStudioTokens
                                                                  .dangerTint
                                                              : AdminStudioTokens
                                                                  .softCircle,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        AdminStudioTokens
                                                            .pillRadius,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      'AI: $aiStatus',
                                                      style: AdminStudioTokens
                                                          .metaCaption
                                                          .copyWith(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        color: AdminStudioTokens
                                                            .inkPrimary,
                                                      ),
                                                    ),
                                                  ),
                                                  Text(
                                                    'Độ tin cậy: $aiConfidence',
                                                    style: AdminStudioTokens
                                                        .metaCaption
                                                        .copyWith(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              if (aiImageType.isNotEmpty) ...[
                                                const SizedBox(height: 6),
                                                Text(
                                                  'Phân loại: $aiImageType',
                                                  style: AdminStudioTokens
                                                      .metaCaption
                                                      .copyWith(
                                                    color: AdminStudioTokens
                                                        .inkPrimary,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ],
                                              if (allLabels.isNotEmpty) ...[
                                                const SizedBox(height: 6),
                                                Text(
                                                  'Nhãn phù hợp:',
                                                  style: AdminStudioTokens
                                                      .metaCaption
                                                      .copyWith(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: AdminStudioTokens
                                                        .successInk,
                                                  ),
                                                ),
                                                const SizedBox(height: 3),
                                                Wrap(
                                                  spacing: 4,
                                                  runSpacing: 4,
                                                  children: allLabels
                                                      .take(6)
                                                      .map((tag) {
                                                    return Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 8,
                                                        vertical: 2,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: AdminStudioTokens
                                                            .successTint,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(
                                                          AdminStudioTokens
                                                              .pillRadius,
                                                        ),
                                                      ),
                                                      child: Text(
                                                        tag,
                                                        style: AdminStudioTokens
                                                            .metaCaption
                                                            .copyWith(
                                                          fontSize: 11,
                                                          color:
                                                              AdminStudioTokens
                                                                  .successInk,
                                                        ),
                                                      ),
                                                    );
                                                  }).toList(),
                                                ),
                                              ],
                                              if (warnings.isNotEmpty ||
                                                  aiError.isNotEmpty) ...[
                                                const SizedBox(height: 6),
                                                Container(
                                                  width: double.infinity,
                                                  padding:
                                                      const EdgeInsets.all(8),
                                                  decoration: BoxDecoration(
                                                    color: AdminStudioTokens
                                                        .warningTint,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      12,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    'Cảnh báo lỗi ảnh: ${[
                                                      ...warnings,
                                                      if (aiError.isNotEmpty)
                                                        aiError,
                                                    ].join(' · ')}',
                                                    style: AdminStudioTokens
                                                        .metaCaption
                                                        .copyWith(
                                                      fontSize: 11,
                                                      color: AdminStudioTokens
                                                          .inkPrimary,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                              if (imageId.isNotEmpty) ...[
                                                const SizedBox(height: 8),
                                                SizedBox(
                                                  width: double.infinity,
                                                  child: OutlinedButton.icon(
                                                    style:
                                                        _kCompactPillOutlinedStyle,
                                                    onPressed: reanalyzingImageId ==
                                                                imageId ||
                                                            reanalyzingAll ||
                                                            !canAnalyzeAi
                                                        ? null
                                                        : () =>
                                                            handleReanalyzeSingle(
                                                              imageId,
                                                            ),
                                                    icon: const Icon(
                                                      LucideIcons.refreshCw,
                                                      size: 13,
                                                      color: AdminStudioTokens
                                                          .iconInk,
                                                    ),
                                                    label: Text(
                                                      reanalyzingImageId ==
                                                              imageId
                                                          ? 'Đang phân tích...'
                                                          : 'Phân tích lại AI',
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                if (amenities.isNotEmpty) ...[
                                  const SizedBox(height: 16),
                                  const Text(
                                    'Tiện ích',
                                    style: AdminStudioTokens.cardTitle,
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: amenities.map((a) {
                                      final label = a is Map
                                          ? '${a['name'] ?? a['code'] ?? ''}'
                                          : '$a';
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(
                                            AdminStudioTokens.pillRadius,
                                          ),
                                          boxShadow:
                                              AdminStudioTokens.cardShadow,
                                        ),
                                        child: Text(
                                          label,
                                          style: AdminStudioTokens.metaCaption
                                              .copyWith(
                                            color: AdminStudioTokens.inkPrimary,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ],
                                const SizedBox(height: 14),
                                AdminStudioInnerCard(
                                  padding: const EdgeInsets.all(15),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Nội quy',
                                        style: AdminStudioTokens.cardTitle,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Nhận phòng: ${rules['checkInFrom'] ?? '14:00'} · Trả phòng: ${rules['checkOutBefore'] ?? '12:00'} · Hút thuốc: ${rules['smokingAllowed'] == true ? 'Cho phép' : 'Không'} · Thú cưng: ${rules['petsAllowed'] == true ? 'Cho phép' : 'Không'} · Tiệc: ${rules['partyAllowed'] == true ? 'Cho phép' : 'Không'}',
                                        style: AdminStudioTokens.bodyRegular,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                    Builder(
                      builder: (_) {
                        final detailStatus =
                            '${currentDetail['status'] ?? (_statusFilter == 'all' ? 'pending_approval' : _statusFilter)}'
                                .trim()
                                .toLowerCase();
                        final isDetailPending = const {
                          '',
                          'pending_approval',
                          'pending',
                        }.contains(detailStatus);
                        return Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            OutlinedButton(
                              style: _kPillOutlinedStyle,
                              onPressed: () => Navigator.of(ctx).pop(),
                              child: const Text('Đóng'),
                            ),
                            if (isDetailPending) ...[
                              OutlinedButton(
                                style: _kPillOutlinedStyle,
                                onPressed: !canModerate
                                    ? null
                                    : () async {
                                        Navigator.of(ctx).pop();
                                        await _openRejectDialog({
                                          ...currentDetail,
                                          'listingId': listingId,
                                        });
                                      },
                                child: const Text('Từ chối căn này'),
                              ),
                              ElevatedButton(
                                style: _kPillElevatedStyle,
                                onPressed: !canModerate
                                    ? null
                                    : () async {
                                        Navigator.of(ctx).pop();
                                        await _handleApprove(listingId);
                                      },
                                child: const Text('Duyệt căn này'),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // Giải thuật suy diễn nhãn trạng thái kiểm duyệt ảnh AI từ dữ liệu thật của bài đăng (cấm hardcode "AI Ảnh: Đạt chuẩn" / "AI An toàn").
  (String, Color) _resolveListingAiBadge(Map<String, dynamic> item) {
    final summary = item['aiImageSummary'] is Map
        ? Map<String, dynamic>.from(item['aiImageSummary'] as Map)
        : const <String, dynamic>{};
    final rawImages =
        item['images'] is List ? item['images'] as List : const <dynamic>[];
    final analyzedCount = int.tryParse(
            '${summary['analyzedCount'] ?? summary['analyzed'] ?? 0}') ??
        0;
    final failedCount =
        int.tryParse('${summary['failedCount'] ?? summary['failed'] ?? 0}') ??
            0;
    final warningCount = int.tryParse('${summary['warningCount'] ?? 0}') ?? 0;

    var imgAnalyzed = 0;
    var imgFailed = 0;
    var imgWarnings = 0;
    for (final img in rawImages) {
      if (img is! Map) continue;
      final st = '${img['aiAnalysisStatus'] ?? ''}'.trim().toLowerCase();
      if (st == 'analyzed') imgAnalyzed++;
      if (st == 'failed') imgFailed++;
      final warns = img['aiWarnings'] ?? img['warnings'];
      if (warns is List && warns.isNotEmpty) imgWarnings += warns.length;
    }

    final totalAnalyzed = analyzedCount > 0 ? analyzedCount : imgAnalyzed;
    final totalFailed = failedCount > 0 ? failedCount : imgFailed;
    final totalWarnings = warningCount > 0 ? warningCount : imgWarnings;

    if (totalWarnings > 0) {
      return (
        'AI Cảnh báo ($totalWarnings)',
        AdminStudioTokens.bentoSolidAmber
      );
    }
    if (totalFailed > 0) {
      return ('AI Lỗi phân tích', AdminStudioTokens.bentoRoseCta);
    }
    if (totalAnalyzed > 0) {
      return (
        'AI Ảnh: Đã phân tích ($totalAnalyzed)',
        AdminStudioTokens.bentoSolidEmerald
      );
    }
    return ('Chờ phân tích AI', AdminStudioTokens.bentoSolidSlate);
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(authNotifierProvider).valueOrNull;
    final canModerate = _isActorAdmin(actor);
    final isDesktopSplit = MediaQuery.sizeOf(context).width >= 1024;
    final firstItem = _listings.isNotEmpty ? _listings.first : null;
    final previewItem = _selectedPreviewListing ?? firstItem;

    Widget buildDesktopListingCard(Map<String, dynamic> item) {
      final listingId = '${item['listingId'] ?? item['id'] ?? ''}';
      final cover = _extractCoverImage(item);
      final address = [
        item['addressLine'],
        item['ward'],
        item['district'],
        item['city'],
      ].where((e) => e != null && '$e'.trim().isNotEmpty).join(', ');
      final price = double.tryParse('${item['basePrice'] ?? 0}') ?? 0;
      final bedrooms = item['bedrooms'] != null ? '${item['bedrooms']}' : '—';
      final bathrooms =
          item['bathrooms'] != null ? '${item['bathrooms']}' : '—';
      final statusRaw =
          '${item['status'] ?? 'pending_approval'}'.trim().toLowerCase();
      final isPending =
          const {'', 'pending_approval', 'pending'}.contains(statusRaw);
      final canActPending =
          canModerate && _processingId != listingId && isPending;
      final isSelected =
          '${previewItem?['listingId'] ?? previewItem?['id'] ?? ''}' ==
              listingId;

      final (badgeText, badgeColor) = switch (statusRaw) {
        'active' => ('Đã duyệt', AdminStudioTokens.bentoSolidEmerald),
        'rejected' => ('Đã từ chối', AdminStudioTokens.bentoRoseCta),
        'inactive' => ('Đã ẩn', AdminStudioTokens.bentoSolidSlate),
        _ => _resolveListingAiBadge(item),
      };

      return GestureDetector(
        onTap: () => setState(() => _selectedPreviewListing = item),
        child: Container(
          key: ValueKey('admin-moderation-row-$listingId'),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected
                  ? AdminStudioTokens.bentoSolidDark
                  : AdminStudioTokens.bentoCardBorder,
              width: isSelected ? 1.5 : 1.0,
            ),
            boxShadow: AdminStudioTokens.bentoCardShadow,
          ),
          child: Row(
            children: [
              if (cover.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AppImage(
                    imageUrl: cover,
                    width: 96,
                    height: 72,
                    fit: BoxFit.cover,
                  ),
                )
              else
                Container(
                  width: 96,
                  height: 72,
                  decoration: BoxDecoration(
                    color: AdminStudioTokens.bentoSoftPanel,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Chưa có ảnh',
                    style: AdminStudioTokens.metaCaption,
                  ),
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${item['title'] ?? 'Chỗ nghỉ'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AdminStudioTokens.bentoSolidDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        AdminSolidBadge(
                          label: badgeText,
                          backgroundColor: badgeColor,
                          minWidth: 0,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (address.isNotEmpty) address,
                        '$bedrooms PN · $bathrooms WC',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF6B7684),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${MoneyFormatter.formatVnd(price.round(), fallback: '0 ₫')} / đêm',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AdminStudioTokens.bentoSolidDark,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton(
                    style: _kCompactPillOutlinedStyle,
                    onPressed: _modalActionLoading
                        ? null
                        : () => _viewDetail(listingId),
                    child: const Text('Xem chi tiết'),
                  ),
                  if (isPending) ...[
                    const SizedBox(width: 6),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AdminStudioTokens.bentoSolidDark,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        minimumSize: const Size(0, 34),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: !canActPending
                          ? null
                          : () => _handleApprove(listingId),
                      child: Text(
                        _processingId == listingId ? 'Đang duyệt...' : 'Duyệt',
                      ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AdminStudioTokens.bentoRoseCta,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: AdminStudioTokens.bentoRoseCta
                            .withValues(alpha: 0.45),
                        disabledForegroundColor: Colors.white70,
                        side: BorderSide.none,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        minimumSize: const Size(0, 34),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed:
                          !canActPending ? null : () => _openRejectDialog(item),
                      child: const Text('Từ chối'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      );
    }

    final Widget? paginationBar =
        (!_loading && (_listings.isNotEmpty || _totalPages > 1))
            ? _AdminPaginationBar(
                page: _page,
                totalPages: _totalPages,
                total: _total,
                unitLabel: 'bài chờ duyệt',
                loading: _loading,
                onPrev: () {
                  setState(() => _page -= 1);
                  _fetchPending();
                },
                onNext: () {
                  setState(() => _page += 1);
                  _fetchPending();
                },
              )
            : null;

    Widget leftQueue = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isDesktopSplit) ...[
          if (_loading)
            const AdminBentoCard(
              padding: EdgeInsets.all(42),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AdminStudioTokens.obsidian,
                ),
              ),
            )
          else if (_listings.isEmpty)
            const AdminBentoCard(
              padding: EdgeInsets.all(36),
              child: Center(
                child: Text(
                  'Không có listing chờ duyệt.',
                  style: AdminStudioTokens.cardSubtitle,
                ),
              ),
            )
          else
            ..._listings.map(buildDesktopListingCard),
        ] else
          AdminStudioGroupCard(
            title: 'Hàng đợi kiểm duyệt',
            trailing: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 11,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(
                  AdminStudioTokens.pillRadius,
                ),
              ),
              child: Text(
                _loading ? 'Đang tải danh sách...' : '$_total bài chờ duyệt',
                style: AdminStudioTokens.metaCaption.copyWith(
                  fontWeight: FontWeight.w500,
                  color: AdminStudioTokens.inkPrimary,
                ),
              ),
            ),
            child: _loading
                ? const Padding(
                    padding: EdgeInsets.all(36),
                    child: Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AdminStudioTokens.obsidian,
                        ),
                      ),
                    ),
                  )
                : _listings.isEmpty
                    ? const AdminStudioInnerCard(
                        padding: EdgeInsets.all(32),
                        child: Center(
                          child: Text(
                            'Không có listing chờ duyệt.',
                            style: AdminStudioTokens.cardSubtitle,
                          ),
                        ),
                      )
                    : Column(
                        children: _listings.map((item) {
                          final listingId =
                              '${item['listingId'] ?? item['id'] ?? ''}';
                          final cover = _extractCoverImage(item);
                          final address = [
                            item['addressLine'],
                            item['ward'],
                            item['district'],
                            item['city'],
                          ]
                              .where(
                                (e) => e != null && '$e'.trim().isNotEmpty,
                              )
                              .join(', ');
                          final price = double.tryParse(
                                '${item['basePrice'] ?? 0}',
                              ) ??
                              0;
                          final hasViewed =
                              _viewedListingIds.contains(listingId);

                          return GestureDetector(
                            onTap: () => setState(
                              () => _selectedPreviewListing = item,
                            ),
                            child: AdminStudioInnerCard(
                              key: ValueKey(
                                'admin-moderation-row-$listingId',
                              ),
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(14),
                              child: Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 10,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      if (cover.isNotEmpty)
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(15),
                                          child: AppImage(
                                            imageUrl: cover,
                                            width: 92,
                                            height: 66,
                                          ),
                                        )
                                      else
                                        Container(
                                          width: 92,
                                          height: 66,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 4,
                                          ),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: AdminStudioTokens.softCircle,
                                            borderRadius:
                                                BorderRadius.circular(15),
                                          ),
                                          child: const FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              'Chưa có ảnh',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.center,
                                              style:
                                                  AdminStudioTokens.metaCaption,
                                            ),
                                          ),
                                        ),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 320,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${item['title'] ?? 'Chỗ nghỉ'}',
                                              style:
                                                  AdminStudioTokens.cardTitle,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${item['propertyType'] ?? 'villa'}${hasViewed ? ' · Đã xem chi tiết' : ''}',
                                              style: AdminStudioTokens
                                                  .cardSubtitle,
                                            ),
                                            if (address.isNotEmpty) ...[
                                              const SizedBox(height: 3),
                                              Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(
                                                    LucideIcons.mapPin,
                                                    size: 12.5,
                                                    color: AdminStudioTokens
                                                        .iconMuted,
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Flexible(
                                                    child: Text(
                                                      address,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: AdminStudioTokens
                                                          .metaCaption,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                            const SizedBox(height: 4),
                                            Text(
                                              MoneyFormatter.formatVnd(
                                                price.round(),
                                                fallback: '0 ₫',
                                              ),
                                              style: AdminStudioTokens.pillText
                                                  .copyWith(
                                                fontSize: 13.5,
                                                color: AdminStudioTokens
                                                    .inkPrimary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      OutlinedButton(
                                        style: _kCompactPillOutlinedStyle,
                                        onPressed: _modalActionLoading
                                            ? null
                                            : () => _viewDetail(listingId),
                                        child: const Text('Xem chi tiết'),
                                      ),
                                      if (const {
                                        '',
                                        'pending_approval',
                                        'pending',
                                      }.contains(
                                        '${item['status'] ?? 'pending_approval'}'
                                            .trim()
                                            .toLowerCase(),
                                      )) ...[
                                        ElevatedButton(
                                          style: _kCompactPillElevatedStyle,
                                          onPressed: !canModerate ||
                                                  _processingId == listingId
                                              ? null
                                              : () => _handleApprove(listingId),
                                          child: Text(
                                            _processingId == listingId
                                                ? 'Đang duyệt...'
                                                : 'Duyệt',
                                          ),
                                        ),
                                        OutlinedButton(
                                          style: _kCompactPillOutlinedStyle,
                                          onPressed: !canModerate ||
                                                  _processingId == listingId
                                              ? null
                                              : () => _openRejectDialog(item),
                                          child: const Text('Từ chối'),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
          ),
        if (!isDesktopSplit && paginationBar != null) ...[
          const SizedBox(height: 14),
          paginationBar,
        ],
      ],
    );

    if (isDesktopSplit) {
      return Padding(
        padding: _studioScrollPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!canModerate)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: AdminStudioInnerCard(
                  warningHighlight: true,
                  padding: EdgeInsets.all(14),
                  child: Text(
                    'Chỉ Quản trị viên (Admin) mới có quyền phê duyệt / từ chối bài đăng.',
                    style: AdminStudioTokens.bodyRegular,
                  ),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _AdminErrorBanner(
                  message: _error!,
                  isOffline: _isOffline,
                  onRetry: _loading ? null : _fetchPending,
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Bài đăng',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: AdminStudioTokens.bentoSolidDark,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: AdminStudioTokens.bentoCardBorder,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        ('pending_approval', 'Chờ duyệt'),
                        ('active', 'Đang hoạt động'),
                        ('rejected', 'Đã từ chối'),
                        ('inactive', 'Đã ẩn'),
                        ('all', 'Tất cả'),
                      ].map((opt) {
                        final selected = _statusFilter == opt.$1;
                        return InkWell(
                          key: Key(
                            'admin_moderation_filter_${opt.$1}',
                          ),
                          borderRadius: BorderRadius.circular(999),
                          onTap: _loading
                              ? null
                              : () {
                                  if (_statusFilter == opt.$1) {
                                    return;
                                  }
                                  setState(() {
                                    _statusFilter = opt.$1;
                                    _page = 1;
                                    _selectedPreviewListing = null;
                                  });
                                  _fetchPending();
                                },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? AdminStudioTokens.bentoSolidDark
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              opt.$2,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: selected
                                    ? Colors.white
                                    : AdminStudioTokens.bentoNavInk,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Scrollbar(
                            controller: _leftScrollCtrl,
                            thumbVisibility: true,
                            child: SingleChildScrollView(
                              controller: _leftScrollCtrl,
                              padding: const EdgeInsets.only(right: 10),
                              child: leftQueue,
                            ),
                          ),
                        ),
                        if (paginationBar != null) ...[
                          const SizedBox(height: 12),
                          paginationBar,
                        ],
                      ],
                    ),
                  ),
                  if (previewItem != null) ...[
                    const SizedBox(width: 16),
                    SizedBox(
                      width: 400,
                      child: _buildDesktopModerationPreviewCard(previewItem),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: _studioScrollPadding(context),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!canModerate)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: AdminStudioInnerCard(
                    warningHighlight: true,
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'Chỉ Quản trị viên (Admin) mới có quyền phê duyệt / từ chối bài đăng.',
                      style: AdminStudioTokens.bodyRegular,
                    ),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _AdminErrorBanner(
                    message: _error!,
                    isOffline: _isOffline,
                    onRetry: _loading ? null : _fetchPending,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: isDesktopSplit
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Bài đăng',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                              color: AdminStudioTokens.bentoSolidDark,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: AdminStudioTokens.bentoCardBorder,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: const [
                                ('pending_approval', 'Chờ duyệt'),
                                ('active', 'Đang hoạt động'),
                                ('rejected', 'Đã từ chối'),
                                ('inactive', 'Đã ẩn'),
                                ('all', 'Tất cả'),
                              ].map((opt) {
                                final selected = _statusFilter == opt.$1;
                                return InkWell(
                                  key: Key(
                                    'admin_moderation_filter_${opt.$1}',
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: _loading
                                      ? null
                                      : () {
                                          if (_statusFilter == opt.$1) {
                                            return;
                                          }
                                          setState(() {
                                            _statusFilter = opt.$1;
                                            _page = 1;
                                            _selectedPreviewListing = null;
                                          });
                                          _fetchPending();
                                        },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? AdminStudioTokens.bentoSolidDark
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      opt.$2,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: selected
                                            ? Colors.white
                                            : AdminStudioTokens.bentoNavInk,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                      )
                    : Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: const [
                          ('pending_approval', 'Chờ duyệt'),
                          ('active', 'Đang hoạt động'),
                          ('rejected', 'Đã từ chối'),
                          ('inactive', 'Đã ẩn'),
                          ('all', 'Tất cả'),
                        ].map((opt) {
                          final selected = _statusFilter == opt.$1;
                          return ChoiceChip(
                            key: Key('admin_moderation_filter_${opt.$1}'),
                            label: Text(opt.$2),
                            selected: selected,
                            onSelected: _loading
                                ? null
                                : (_) {
                                    if (_statusFilter == opt.$1) return;
                                    setState(() {
                                      _statusFilter = opt.$1;
                                      _page = 1;
                                      _selectedPreviewListing = null;
                                    });
                                    _fetchPending();
                                  },
                          );
                        }).toList(),
                      ),
              ),
              if (isDesktopSplit && previewItem != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: leftQueue),
                    const SizedBox(width: 16),
                    SizedBox(
                      width: 400,
                      child: _buildDesktopModerationPreviewCard(previewItem),
                    ),
                  ],
                )
              else
                leftQueue,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopModerationPreviewCard(Map<String, dynamic> item) {
    final listingId = '${item['listingId'] ?? item['id'] ?? ''}';
    final cover = _extractCoverImage(item);
    final title = '${item['title'] ?? 'Chỗ nghỉ'}';
    final address = [
      item['addressLine'],
      item['ward'],
      item['district'],
      item['city'],
    ].where((e) => e != null && '$e'.trim().isNotEmpty).join(', ');
    final price = double.tryParse('${item['basePrice'] ?? 0}') ?? 0;
    final maxGuests = item['maxGuests'] != null ? '${item['maxGuests']}' : '—';
    final bedrooms = item['bedrooms'] != null ? '${item['bedrooms']}' : '—';
    final bathrooms = item['bathrooms'] != null ? '${item['bathrooms']}' : '—';
    final description =
        '${item['description'] ?? 'Chưa có mô tả chi tiết cho chỗ nghỉ này.'}'
            .trim();
    final isApproved = _statusFilter == 'active' ||
        '${item['status'] ?? ''}'.toLowerCase() == 'active';
    final (aiBadgeLabel, aiBadgeColor) = _resolveListingAiBadge(item);

    return AdminBentoCard(
      padding: EdgeInsets.zero,
      child: Scrollbar(
        controller: _rightScrollCtrl,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _rightScrollCtrl,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Chi tiết bài đăng',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AdminStudioTokens.bentoSolidDark,
                      ),
                    ),
                  ),
                  AdminSolidBadge(
                    label: aiBadgeLabel,
                    backgroundColor: aiBadgeColor,
                    minWidth: 0,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'VILLA-$listingId',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AdminStudioTokens.bentoRoseCta,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (cover.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: AppImage(
                    imageUrl: cover,
                    width: double.infinity,
                    height: 190,
                    fit: BoxFit.cover,
                  ),
                )
              else
                Container(
                  height: 160,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: AdminStudioTokens.bentoSoftPanel,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Chưa có ảnh đại diện',
                    style: AdminStudioTokens.metaCaption,
                  ),
                ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AdminStudioTokens.bentoSolidDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AdminSolidBadge(
                    label: 'VILLA-$listingId',
                    backgroundColor: AdminStudioTokens.bentoSoftPanel,
                    foregroundColor: AdminStudioTokens.bentoRoseCta,
                    minWidth: 0,
                  ),
                ],
              ),
              if (address.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  address,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF6B7684),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: const BoxDecoration(
                  border: Border.symmetric(
                    horizontal: BorderSide(
                      color: AdminStudioTokens.bentoCardBorder,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _previewSpecCell('$maxGuests khách', 'Sức chứa'),
                    _previewSpecCell('$bedrooms phòng', 'Phòng ngủ'),
                    _previewSpecCell('$bathrooms WC', 'Phòng tắm'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Giới thiệu biệt thự',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AdminStudioTokens.bentoSolidDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF4B5563),
                  height: 1.45,
                ),
              ),
              if (isApproved) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AdminStudioTokens.bentoSoftPanel,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AdminStudioTokens.bentoCardBorder,
                    ),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lịch trống của căn (chuẩn Guest)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Ngày trống hiển thị bình thường · Ngày đã đặt hiển thị gạch ngang.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF6B7684),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${MoneyFormatter.formatVnd(price.round(), fallback: '0 ₫')} / đêm',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AdminStudioTokens.bentoRoseCta,
                          ),
                        ),
                        const Text(
                          'Giá niêm yết chủ nhà',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF6B7684),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: _kCompactPillOutlinedStyle,
                    onPressed: () => _viewDetail(listingId),
                    child: const Text('Mở toàn bộ'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _previewSpecCell(String val, String label) {
    return Column(
      children: [
        Text(
          val,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AdminStudioTokens.bentoSolidDark,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Color(0xFF6B7684)),
        ),
      ],
    );
  }
}

// ── 4. HỒ SƠ ĐĂNG KÝ HOST (/admin/ho-so-host) ──
class _AdminHostApplicationsTab extends ConsumerStatefulWidget {
  const _AdminHostApplicationsTab();

  @override
  ConsumerState<_AdminHostApplicationsTab> createState() =>
      _AdminHostApplicationsTabState();
}

class _AdminHostApplicationsTabState
    extends ConsumerState<_AdminHostApplicationsTab> {
  String _status = 'pending';
  List<Map<String, dynamic>> _applications = const [];
  int _appPage = 1;
  int _appTotal = 0;
  int _appTotalPages = 1;
  String? _selectedId;
  bool _loadingList = true;
  bool _loadingDetail = false;
  final TextEditingController _rejectReasonCtrl = TextEditingController();
  String? _error;
  bool _isOffline = false;
  String? _message;

  // Legacy Verifications state
  String _verificationStatus = 'all';
  List<Map<String, dynamic>> _verifications = const [];
  int _verificationPage = 1;
  int _verificationTotal = 0;
  int _verificationTotalPages = 1;
  bool _loadingVerifications = true;
  String? _verificationError;
  bool _verificationOffline = false;
  String? _processingVerificationId;

  @override
  void initState() {
    super.initState();
    _fetchApplications();
    _fetchVerifications();
  }

  @override
  void dispose() {
    _rejectReasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchApplications({bool preserveError = false}) async {
    setState(() {
      _loadingList = true;
      if (!preserveError) {
        _error = null;
        _isOffline = false;
      }
    });
    try {
      final result = await ref
          .read(adminPortalViewModelProvider)
          .getAdminHostApplicationsPaginated(
            status: _status,
            page: _appPage,
            limit: 20,
          );
      if (!mounted) return;
      setState(() {
        _applications = result.items;
        _appPage = result.page;
        _appTotal = result.total;
        _appTotalPages = result.totalPages;
        _loadingList = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể tải danh sách hồ sơ host.',
        );
        _loadingList = false;
      });
    }
  }

  Future<void> _fetchVerifications({bool preserveError = false}) async {
    setState(() {
      _loadingVerifications = true;
      if (!preserveError) {
        _verificationError = null;
        _verificationOffline = false;
      }
    });
    try {
      final result = await ref
          .read(adminPortalViewModelProvider)
          .getAdminVerificationsPaginated(
            status: _verificationStatus,
            page: _verificationPage,
            limit: 20,
          );
      if (!mounted) return;
      setState(() {
        _verifications = result.items;
        _verificationPage = result.page;
        _verificationTotal = result.total;
        _verificationTotalPages = result.totalPages;
        _loadingVerifications = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifications = const [];
        _verificationOffline = AdminPortalViewModel.isOfflineError(e);
        _verificationError = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể tải danh sách Legacy Verifications.',
        );
        _loadingVerifications = false;
      });
    }
  }

  Future<void> _approveVerification(String verificationId) async {
    if (verificationId.isEmpty) return;
    final actor = ref.read(authNotifierProvider).valueOrNull;
    if (!_isActorAdmin(actor)) {
      setState(() {
        _error = 'Chỉ Quản trị viên (Admin) mới có quyền duyệt xác minh (403).';
      });
      return;
    }
    // CONFLICT-RESOLVED: Chặn thao tác duyệt trên bản ghi xác minh đã xử lý để tránh lỗi HTTP 409.
    final targetItem = _verifications
        .where((item) =>
            '${item['verificationId'] ?? item['id'] ?? ''}' == verificationId)
        .firstOrNull;
    if (targetItem != null &&
        !AdminStatusHelper.canReviewSubmission(targetItem['status'])) {
      return;
    }

    setState(() {
      _processingVerificationId = verificationId;
      _error = null;
      _verificationError = null;
      _message = null;
    });
    try {
      await ref
          .read(adminPortalViewModelProvider)
          .approveHostVerification(verificationId);
      if (!mounted) return;
      setState(() => _message = 'Đã duyệt xác minh #$verificationId.');
      AppToast.show(
        context,
        'Đã duyệt xác minh #$verificationId.',
        type: AppToastType.success,
      );
      await _fetchVerifications();
    } catch (e) {
      if (!mounted) return;
      final status = AdminPortalViewModel.extractStatusCode(e);
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể duyệt xác minh.',
        );
      });
      if (status == 409) {
        await _fetchVerifications(preserveError: true);
      }
    } finally {
      if (mounted) setState(() => _processingVerificationId = null);
    }
  }

  Future<void> _rejectVerification(String verificationId) async {
    if (verificationId.isEmpty) return;
    final actor = ref.read(authNotifierProvider).valueOrNull;
    if (!_isActorAdmin(actor)) {
      setState(() {
        _error =
            'Chỉ Quản trị viên (Admin) mới có quyền từ chối xác minh (403).';
      });
      return;
    }
    // CONFLICT-RESOLVED: Chặn thao tác từ chối trên bản ghi xác minh không còn ở trạng thái pending.
    final targetItem = _verifications
        .where((item) =>
            '${item['verificationId'] ?? item['id'] ?? ''}' == verificationId)
        .firstOrNull;
    if (targetItem != null &&
        !AdminStatusHelper.canReviewSubmission(targetItem['status'])) {
      return;
    }

    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppModal(
        title: 'Từ chối xác minh #$verificationId',
        subtitle: 'Nhập lý do từ chối giấy tờ xác minh này.',
        maxWidth: 440,
        actions: [
          OutlinedButton(
            style: _kPillOutlinedStyle,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            style: _kPillElevatedStyle,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Từ chối'),
          ),
        ],
        child: TextField(
          controller: reasonCtrl,
          maxLines: 3,
          decoration: _multilineInputDecoration(
            hintText: 'Ví dụ: Ảnh giấy tờ bị mờ hoặc hết hạn...',
          ),
        ),
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();

    if (confirmed != true) return;
    if (reason.isEmpty) {
      setState(() => _error = 'Vui lòng nhập lý do từ chối xác minh.');
      return;
    }

    setState(() {
      _processingVerificationId = verificationId;
      _error = null;
      _verificationError = null;
      _message = null;
    });
    try {
      await ref
          .read(adminPortalViewModelProvider)
          .rejectHostVerification(verificationId, reason);
      if (!mounted) return;
      setState(() => _message = 'Đã từ chối xác minh #$verificationId.');
      await _fetchVerifications();
    } catch (e) {
      if (!mounted) return;
      final status = AdminPortalViewModel.extractStatusCode(e);
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể từ chối xác minh.',
        );
      });
      if (status == 409) {
        await _fetchVerifications(preserveError: true);
      }
    } finally {
      if (mounted) setState(() => _processingVerificationId = null);
    }
  }

  Future<void> _openApplicationDetail(String applicationId) async {
    if (applicationId.isEmpty || _loadingDetail) return;
    setState(() {
      _selectedId = applicationId;
      _loadingDetail = true;
      _error = null;
      _isOffline = false;
      _message = null;
      _rejectReasonCtrl.clear();
    });
    try {
      final detail = await ref
          .read(adminPortalViewModelProvider)
          .getAdminHostApplicationDetail(applicationId);
      if (!mounted) return;
      setState(() {
        _loadingDetail = false;
      });
      await _showHostApplicationDetailDialog(applicationId, detail);
      if (mounted) {
        setState(() {
          _selectedId = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể tải chi tiết hồ sơ host.',
        );
        _selectedId = null;
        _loadingDetail = false;
      });
    }
  }

  Future<void> _showHostApplicationDetailDialog(
    String applicationId,
    Map<String, dynamic> initialDetail,
  ) async {
    final Map<String, dynamic> currentDetail = initialDetail;
    bool actionLoading = false;
    String? rejectReasonError;
    String? modalError;
    bool modalIsOffline = false;
    final actor = ref.read(authNotifierProvider).valueOrNull;
    final canManageHostApps = _isActorAdmin(actor);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final appId =
              '${currentDetail['applicationId'] ?? currentDetail['id'] ?? applicationId}';
          final rawDocuments = currentDetail['documents'] is List
              ? (currentDetail['documents'] as List)
              : const <dynamic>[];
          final legacyUrls = currentDetail['documentUrls'] is List
              ? (currentDetail['documentUrls'] as List)
              : const <dynamic>[];
          final documents = rawDocuments.isNotEmpty
              ? rawDocuments
              : legacyUrls
                  .where((u) => u != null && '$u'.trim().isNotEmpty)
                  .map(
                    (u) => <String, dynamic>{
                      'documentType': 'cccd',
                      'side': 'legacy',
                      'url': '$u'.trim(),
                    },
                  )
                  .toList();

          Future<void> handleApprove() async {
            if (appId.isEmpty) return;
            final latestActor = ref.read(authNotifierProvider).valueOrNull;
            if (!_isActorAdmin(latestActor)) {
              setModalState(() {
                modalError =
                    'Chỉ Quản trị viên (Admin) mới có quyền phê duyệt hồ sơ host (403).';
                modalIsOffline = false;
              });
              return;
            }

            setModalState(() {
              actionLoading = true;
              modalError = null;
              rejectReasonError = null;
              modalIsOffline = false;
            });
            try {
              await ref
                  .read(adminPortalViewModelProvider)
                  .approveHostApplication(appId);
              if (ctx.mounted) {
                Navigator.of(ctx).pop();
              }
              if (!mounted) return;
              final successMsg =
                  'Đã duyệt hồ sơ chủ nhà #$appId. Hồ sơ đã chuyển vào mục "Đã duyệt".';
              setState(() {
                _message = successMsg;
                _error = null;
                _isOffline = false;
              });
              AppToast.show(context, successMsg, type: AppToastType.success);
              await _fetchApplications();
            } catch (e) {
              final status = AdminPortalViewModel.extractStatusCode(e);
              final errMsg = AdminPortalViewModel.extractErrorMessage(
                e,
                'Không thể duyệt hồ sơ.',
              );
              final offline = AdminPortalViewModel.isOfflineError(e);
              if (ctx.mounted) {
                setModalState(() {
                  actionLoading = false;
                  modalError = errMsg;
                  modalIsOffline = offline;
                });
              }
              if (status == 409 && mounted) {
                await _fetchApplications(preserveError: true);
              }
            }
          }

          Future<void> handleReject() async {
            if (appId.isEmpty) return;
            final latestActor = ref.read(authNotifierProvider).valueOrNull;
            if (!_isActorAdmin(latestActor)) {
              setModalState(() {
                modalError =
                    'Chỉ Quản trị viên (Admin) mới có quyền từ chối hồ sơ host (403).';
                modalIsOffline = false;
              });
              return;
            }

            final reason = _rejectReasonCtrl.text.trim();
            if (reason.isEmpty) {
              setModalState(() {
                rejectReasonError = 'Vui lòng nhập lý do từ chối.';
              });
              return;
            }

            setModalState(() {
              actionLoading = true;
              modalError = null;
              rejectReasonError = null;
              modalIsOffline = false;
            });
            try {
              await ref
                  .read(adminPortalViewModelProvider)
                  .rejectHostApplication(appId, reason);
              if (ctx.mounted) {
                Navigator.of(ctx).pop();
              }
              if (!mounted) return;
              final infoMsg =
                  'Đã từ chối hồ sơ chủ nhà #$appId. Hồ sơ đã chuyển vào mục "Từ chối".';
              setState(() {
                _message = infoMsg;
                _error = null;
                _isOffline = false;
              });
              AppToast.show(context, infoMsg, type: AppToastType.info);
              await _fetchApplications();
            } catch (e) {
              final status = AdminPortalViewModel.extractStatusCode(e);
              final errMsg = AdminPortalViewModel.extractErrorMessage(
                e,
                'Không thể từ chối hồ sơ.',
              );
              final offline = AdminPortalViewModel.isOfflineError(e);
              if (ctx.mounted) {
                setModalState(() {
                  actionLoading = false;
                  modalError = errMsg;
                  modalIsOffline = offline;
                });
              }
              if (status == 409 && mounted) {
                await _fetchApplications(preserveError: true);
              }
            }
          }

          Future<void> handleRequestMoreInfo() async {
            if (appId.isEmpty) return;
            final latestActor = ref.read(authNotifierProvider).valueOrNull;
            if (!_isActorAdmin(latestActor)) {
              setModalState(() {
                modalError =
                    'Chỉ Quản trị viên (Admin) mới có quyền yêu cầu bổ sung hồ sơ host (403).';
                modalIsOffline = false;
              });
              return;
            }

            final reason = _rejectReasonCtrl.text.trim();
            if (reason.isEmpty) {
              setModalState(() {
                rejectReasonError =
                    'Vui lòng nhập nội dung cần ứng viên bổ sung hoặc chụp lại.';
              });
              return;
            }

            setModalState(() {
              actionLoading = true;
              modalError = null;
              rejectReasonError = null;
              modalIsOffline = false;
            });
            try {
              await ref
                  .read(adminPortalViewModelProvider)
                  .requestMoreInfoHostApplication(appId, reason);
              if (ctx.mounted) {
                Navigator.of(ctx).pop();
              }
              if (!mounted) return;
              final infoMsg =
                  'Đã gửi yêu cầu bổ sung chứng từ cho hồ sơ #$appId.';
              setState(() {
                _message = infoMsg;
                _error = null;
                _isOffline = false;
              });
              AppToast.show(context, infoMsg, type: AppToastType.info);
              await _fetchApplications();
            } catch (e) {
              final errMsg = AdminPortalViewModel.extractErrorMessage(
                e,
                'Không thể gửi yêu cầu bổ sung hồ sơ.',
              );
              final offline = AdminPortalViewModel.isOfflineError(e);
              if (ctx.mounted) {
                setModalState(() {
                  actionLoading = false;
                  modalError = errMsg;
                  modalIsOffline = offline;
                });
              }
            }
          }

          final viewInsets = MediaQuery.viewInsetsOf(ctx);
          final screenHeight = MediaQuery.sizeOf(ctx).height;
          final maxDialogHeight = math.min(
            780.0,
            math.max(240.0, screenHeight - viewInsets.bottom - 36),
          );

          return Dialog(
            key: const Key('admin_host_app_detail_dialog'),
            backgroundColor: AdminStudioTokens.groupSurface,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius:
                  BorderRadius.circular(AdminStudioTokens.modalRadius),
              side: const BorderSide(
                color: AdminStudioTokens.groupBorder,
                width: 1.2,
              ),
            ),
            insetPadding: EdgeInsets.fromLTRB(
              12,
              16,
              12,
              math.max(16, viewInsets.bottom + 12),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 620,
                maxHeight: maxDialogHeight,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (modalError != null) ...[
                      _AdminErrorBanner(
                        message: modalError!,
                        isOffline: modalIsOffline,
                      ),
                      const SizedBox(height: 12),
                    ],
                    AdminStudioInnerCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${currentDetail['contactName'] ?? (currentDetail['user'] is Map ? currentDetail['user']['name'] : null) ?? 'Hồ sơ host'}',
                                      style: AdminStudioTokens.headerGreeting,
                                    ),
                                    const SizedBox(height: 8),
                                    _buildHostAppStatusBadge(
                                      currentDetail['status'],
                                    ),
                                  ],
                                ),
                              ),
                              AdminStudioCircleButton(
                                icon: LucideIcons.x,
                                tooltip: 'Đóng chi tiết',
                                circleColor: AdminStudioTokens.softCircle,
                                onTap: actionLoading
                                    ? null
                                    : () => Navigator.of(ctx).pop(),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'SĐT: ${currentDetail['phone'] ?? '-'} · Loại: ${currentDetail['profileType'] ?? 'individual'}',
                            style: AdminStudioTokens.cardSubtitle,
                          ),
                          if (currentDetail['idNumber'] != null ||
                              currentDetail['idNumberMasked'] != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Số định danh (KYC): ${AdminPortalViewModel.maskKycIdentifier('${currentDetail['idNumberMasked'] ?? currentDetail['idNumber'] ?? ''}')}',
                              style: AdminStudioTokens.cardSubtitle,
                            ),
                          ],
                          const SizedBox(height: 4),
                          Text(
                            'Địa chỉ kinh doanh: ${currentDetail['businessAddress'] ?? '-'}',
                            style: AdminStudioTokens.bodyRegular,
                          ),
                          if (currentDetail['note'] != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Ghi chú: ${currentDetail['note']}',
                              style: AdminStudioTokens.bodyRegular,
                            ),
                          ],
                          if (currentDetail['rejectReason'] != null &&
                              '${currentDetail['rejectReason']}'
                                  .isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AdminStudioTokens.dangerTint,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                'Lý do từ chối trước đó: ${currentDetail['rejectReason']}',
                                style: AdminStudioTokens.bodyRegular.copyWith(
                                  color: AdminStudioTokens.dangerInk,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        'Giấy tờ xác minh (${documents.length})',
                        style: AdminStudioTokens.sectionTitle,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (documents.isNotEmpty)
                      ...documents.map((rawDoc) {
                        final doc = rawDoc is Map
                            ? Map<String, dynamic>.from(rawDoc)
                            : const <String, dynamic>{};
                        final docKeyId =
                            '${doc['id'] ?? doc['fileUrl'] ?? doc['originalFilename'] ?? ''}';
                        return AdminKycDocumentViewer(
                          key: ValueKey('kyc-doc-$appId-$docKeyId'),
                          viewModel: ref.read(adminPortalViewModelProvider),
                          applicationId: appId,
                          document: doc,
                        );
                      })
                    else
                      const AdminStudioInnerCard(
                        child: Text(
                          'Không có giấy tờ đính kèm.',
                          style: AdminStudioTokens.cardSubtitle,
                        ),
                      ),
                    const SizedBox(height: 6),
                    // CONFLICT-RESOLVED: Chỉ hiển thị form phê duyệt/từ chối khi hồ sơ thực sự ở trạng thái pending (tránh HTTP 409).
                    if (AdminStatusHelper.classifyReviewStatus(
                          currentDetail['status'],
                        ).kind ==
                        AdminReviewStatusKind.approved)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: AdminStudioTokens.successTint,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              LucideIcons.circleCheck,
                              color: AdminStudioTokens.successInk,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Hồ sơ này đã được phê duyệt thành công. Người dùng đã có quyền Host.',
                                style: AdminStudioTokens.bodyRegular.copyWith(
                                  color: AdminStudioTokens.successInk,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (AdminStatusHelper.classifyReviewStatus(
                          currentDetail['status'],
                        ).kind ==
                        AdminReviewStatusKind.rejected)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: AdminStudioTokens.dangerTint,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              LucideIcons.circleX,
                              color: AdminStudioTokens.dangerInk,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Hồ sơ này đã bị từ chối.',
                                    style:
                                        AdminStudioTokens.bodyRegular.copyWith(
                                      color: AdminStudioTokens.dangerInk,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  if (currentDetail['rejectReason'] != null &&
                                      '${currentDetail['rejectReason']}'
                                          .trim()
                                          .isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Lý do từ chối: ${currentDetail['rejectReason']}',
                                      style: AdminStudioTokens.bodyRegular,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (AdminStatusHelper.canReviewSubmission(
                      currentDetail['status'],
                    ))
                      AdminStudioInnerCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Quyết định xét duyệt',
                              style: AdminStudioTokens.cardTitle,
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              key: const Key(
                                'admin_host_app_reject_reason_field',
                              ),
                              controller: _rejectReasonCtrl,
                              maxLines: 3,
                              onChanged: (_) {
                                if (rejectReasonError != null) {
                                  setModalState(
                                    () => rejectReasonError = null,
                                  );
                                }
                              },
                              decoration: _multilineInputDecoration(
                                hintText:
                                    'Nhập lý do nếu bạn muốn từ chối hồ sơ này...',
                                errorText: rejectReasonError,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                ElevatedButton(
                                  style: _kPillElevatedStyle,
                                  onPressed: !canManageHostApps || actionLoading
                                      ? null
                                      : handleApprove,
                                  child: Text(
                                    actionLoading
                                        ? 'Đang xử lý...'
                                        : 'Phê duyệt hồ sơ',
                                  ),
                                ),
                                OutlinedButton(
                                  key: const Key(
                                    'admin_host_app_request_more_info_btn',
                                  ),
                                  style: _kPillOutlinedStyle,
                                  onPressed: !canManageHostApps || actionLoading
                                      ? null
                                      : handleRequestMoreInfo,
                                  child: const Text('Yêu cầu bổ sung'),
                                ),
                                OutlinedButton(
                                  key: const Key(
                                    'admin_host_app_reject_btn',
                                  ),
                                  style: _kPillOutlinedStyle,
                                  onPressed: !canManageHostApps || actionLoading
                                      ? null
                                      : handleReject,
                                  child: const Text('Từ chối'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHostAppStatusBadge(dynamic rawStatus) {
    final status = '$rawStatus'.toLowerCase();
    if (status == 'approved') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AdminStudioTokens.successTint,
          borderRadius: BorderRadius.circular(AdminStudioTokens.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              LucideIcons.circleCheck,
              size: 13.5,
              color: AdminStudioTokens.successInk,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Đã phê duyệt (Đã cấp quyền Host)',
                style: AdminStudioTokens.metaCaption.copyWith(
                  color: AdminStudioTokens.successInk,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (status == 'rejected') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AdminStudioTokens.dangerTint,
          borderRadius: BorderRadius.circular(AdminStudioTokens.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              LucideIcons.circleX,
              size: 13.5,
              color: AdminStudioTokens.dangerInk,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Đã từ chối',
                style: AdminStudioTokens.metaCaption.copyWith(
                  color: AdminStudioTokens.dangerInk,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (status == 'supplement_required') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AdminStudioTokens.warningTint,
          borderRadius: BorderRadius.circular(AdminStudioTokens.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              LucideIcons.fileWarning,
              size: 13.5,
              color: AdminStudioTokens.warningInk,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Yêu cầu bổ sung hồ sơ',
                style: AdminStudioTokens.metaCaption.copyWith(
                  color: AdminStudioTokens.warningInk,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AdminStudioTokens.warningTint,
        borderRadius: BorderRadius.circular(AdminStudioTokens.pillRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            LucideIcons.clock,
            size: 13.5,
            color: AdminStudioTokens.warningInk,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Chờ phê duyệt',
              style: AdminStudioTokens.metaCaption.copyWith(
                color: AdminStudioTokens.warningInk,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Giải thuật hiển thị nhãn trạng thái chỉ đọc cho bản ghi Legacy Verification đã hoàn tất xét duyệt.
  Widget _buildVerificationReadOnlyChip(
    AdminReviewStatusClassification reviewInfo, {
    required String verificationId,
  }) {
    final (Color bg, Color fg, IconData icon) = switch (reviewInfo.kind) {
      AdminReviewStatusKind.approved => (
          AdminStudioTokens.successTint,
          AdminStudioTokens.successInk,
          LucideIcons.circleCheck,
        ),
      AdminReviewStatusKind.supplementRequired => (
          AdminStudioTokens.warningTint,
          AdminStudioTokens.warningInk,
          LucideIcons.fileWarning,
        ),
      AdminReviewStatusKind.rejected || AdminReviewStatusKind.revoked => (
          AdminStudioTokens.dangerTint,
          AdminStudioTokens.dangerInk,
          LucideIcons.circleX,
        ),
      AdminReviewStatusKind.pending || AdminReviewStatusKind.closed => (
          AdminStudioTokens.softCircle,
          AdminStudioTokens.inkSecondary,
          LucideIcons.info,
        ),
    };

    return Container(
      key: ValueKey('admin-verification-readonly-$verificationId'),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AdminStudioTokens.pillRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              reviewInfo.badgeLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AdminStudioTokens.metaCaption.copyWith(
                color: fg,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusFilterChip(String value, String label, IconData icon) {
    final isSelected = _status == value;
    return AdminStudioFilterPill(
      key: Key('admin_host_app_filter_$value'),
      label: label,
      icon: icon,
      selected: isSelected,
      onTap: () {
        if (_status == value) return;
        setState(() {
          _status = value;
          _appPage = 1;
          _selectedId = null;
        });
        _fetchApplications();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(authNotifierProvider).valueOrNull;
    final canManageHostApps = _isActorAdmin(actor);

    final listSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminStudioGroupCard(
          title: 'Hồ sơ đăng ký Host',
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AdminStudioTokens.pillRadius),
            ),
            child: Text(
              '$_appTotal hồ sơ',
              style: AdminStudioTokens.metaCaption.copyWith(
                fontWeight: FontWeight.w500,
                color: AdminStudioTokens.inkPrimary,
              ),
            ),
          ),
          child: _loadingList
              ? const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AdminStudioTokens.obsidian,
                      ),
                    ),
                  ),
                )
              : _applications.isEmpty
                  ? AdminStudioInnerCard(
                      padding: const EdgeInsets.all(28),
                      child: Center(
                        child: Text(
                          _status == 'pending'
                              ? 'Không có hồ sơ nào đang chờ duyệt.'
                              : _status == 'approved'
                                  ? 'Chưa có hồ sơ nào đã duyệt.'
                                  : _status == 'rejected'
                                      ? 'Chưa có hồ sơ nào bị từ chối.'
                                      : 'Không có hồ sơ host phù hợp.',
                          style: AdminStudioTokens.cardSubtitle,
                        ),
                      ),
                    )
                  : Column(
                      children: _applications.map((app) {
                        final appId =
                            '${app['applicationId'] ?? app['id'] ?? ''}';
                        final user = app['user'] is Map
                            ? Map<String, dynamic>.from(app['user'] as Map)
                            : const <String, dynamic>{};
                        final name =
                            '${user['name'] ?? app['contactName'] ?? 'Host #$appId'}';
                        final avatarUrl = _resolveAdminUserAvatarUrl(
                          user,
                          actor: actor,
                          userId:
                              '${app['userId'] ?? user['id'] ?? user['userId'] ?? ''}',
                        );
                        final rawEmail =
                            '${user['email'] ?? app['contactEmail'] ?? ''}'
                                .trim();
                        final rawPhone =
                            '${app['phone'] ?? user['phone'] ?? ''}'.trim();
                        final contactLine = [
                          if (rawEmail.isNotEmpty && rawEmail != '-') rawEmail,
                          if (rawPhone.isNotEmpty && rawPhone != '-') rawPhone,
                        ].join(' · ');
                        final status = '${app['status'] ?? 'pending'}';
                        final selected = appId == _selectedId;

                        return AdminStudioInnerCard(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(14),
                          selected: selected,
                          onTap: _loadingDetail
                              ? null
                              : () => _openApplicationDetail(appId),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              AdminStudioAvatar(
                                name: name,
                                imageUrl: avatarUrl,
                                size: 40,
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      style: AdminStudioTokens.cardTitle,
                                    ),
                                    if (contactLine.isNotEmpty)
                                      Text(
                                        contactLine,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AdminStudioTokens.cardSubtitle,
                                      ),
                                    const SizedBox(height: 4),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          LucideIcons.fileText,
                                          size: 12.5,
                                          color: AdminStudioTokens.iconMuted,
                                        ),
                                        const SizedBox(width: 5),
                                        Flexible(
                                          child: Text(
                                            '${status == 'approved' ? 'Đã duyệt' : status == 'rejected' ? 'Đã từ chối' : 'Chờ duyệt'} · Giấy tờ: ${app['documentCount'] ?? 0}',
                                            style: AdminStudioTokens.metaCaption
                                                .copyWith(
                                              color: AdminStudioTokens
                                                  .inkSecondary,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        Semantics(
                                          button: true,
                                          enabled: !_loadingDetail,
                                          label: _loadingDetail && selected
                                              ? 'Đang tải...'
                                              : 'Chi tiết',
                                          child: Tooltip(
                                            message: _loadingDetail && selected
                                                ? 'Đang tải...'
                                                : 'Chi tiết',
                                            child: InkWell(
                                              key: ValueKey(
                                                'admin-host-app-detail-$appId',
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(
                                                AdminStudioTokens.pillRadius,
                                              ),
                                              onTap: _loadingDetail
                                                  ? null
                                                  : () =>
                                                      _openApplicationDetail(
                                                        appId,
                                                      ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.all(4),
                                                child:
                                                    _loadingDetail && selected
                                                        ? const SizedBox(
                                                            width: 14,
                                                            height: 14,
                                                            child:
                                                                CircularProgressIndicator(
                                                              strokeWidth: 1.6,
                                                              color:
                                                                  AdminStudioTokens
                                                                      .iconInk,
                                                            ),
                                                          )
                                                        : Icon(
                                                            LucideIcons.info,
                                                            size: 15,
                                                            color: _loadingDetail
                                                                ? AdminStudioTokens
                                                                    .inkSubtle
                                                                : AdminStudioTokens
                                                                    .iconInk,
                                                          ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
        ),
        if (_appTotalPages > 1 || _applications.isNotEmpty) ...[
          const SizedBox(height: 12),
          _AdminPaginationBar(
            page: _appPage,
            totalPages: _appTotalPages,
            total: _appTotal,
            unitLabel: 'hồ sơ',
            loading: _loadingList,
            onPrev: () {
              setState(() => _appPage -= 1);
              _fetchApplications();
            },
            onNext: () {
              setState(() => _appPage += 1);
              _fetchApplications();
            },
          ),
        ],
      ],
    );

    final verificationsSection = AdminStudioGroupCard(
      title: 'Bảng Legacy Verifications',
      trailing: AdminStudioPillDropdown<String>(
        value: _verificationStatus,
        minHeight: 36,
        maxWidth: 220,
        isExpanded: false,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        items: const [
          DropdownMenuItem(
            value: 'all',
            child: Text(
              'Tất cả',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          DropdownMenuItem(
            value: 'pending',
            child: Text(
              'Chờ duyệt',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          DropdownMenuItem(
            value: 'approved',
            child: Text(
              'Đã duyệt',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          DropdownMenuItem(
            value: 'rejected',
            child: Text(
              'Từ chối',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
        onChanged: (value) {
          if (value == null) return;
          setState(() {
            _verificationStatus = value;
            _verificationPage = 1;
          });
          _fetchVerifications();
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_verificationError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _AdminErrorBanner(
                message: _verificationError!,
                isOffline: _verificationOffline,
                onRetry: _loadingVerifications ? null : _fetchVerifications,
              ),
            ),
          if (_loadingVerifications)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AdminStudioTokens.obsidian,
                  ),
                ),
              ),
            )
          else if (_verifications.isEmpty && _verificationError == null)
            const AdminStudioInnerCard(
              padding: EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              child: Center(
                child: Text(
                  'Không có bản ghi Legacy Verification nào.',
                  style: AdminStudioTokens.cardSubtitle,
                ),
              ),
            )
          else if (_verifications.isNotEmpty)
            Column(
              children: _verifications.map((v) {
                final verificationId =
                    '${v['verificationId'] ?? v['id'] ?? ''}';
                final vUserMap = v['user'] is Map
                    ? Map<String, dynamic>.from(v['user'] as Map)
                    : v;
                final hostName =
                    '${v['fullName'] ?? (v['user'] is Map ? v['user']['fullName'] : null) ?? 'Host #${v['userId'] ?? verificationId}'}';
                final verificationAvatarUrl = _resolveAdminUserAvatarUrl(
                  vUserMap,
                  actor: actor,
                  userId: '${v['hostId'] ?? v['userId'] ?? ''}',
                );
                final vType =
                    '${v['verificationType'] ?? v['documentType'] ?? 'identity'}';
                // CONFLICT-RESOLVED: Chỉ hiển thị nút "Duyệt xác minh" và "Từ chối" khi bản ghi đang ở trạng thái 'pending', thay thế bằng chip chỉ đọc khi đã duyệt/từ chối để ngăn HTTP 409.
                final reviewInfo =
                    AdminStatusHelper.classifyReviewStatus(v['status']);
                final rawIdNum =
                    '${v['idNumberMasked'] ?? v['idNumber'] ?? ''}'.trim();
                final maskedIdNum = rawIdNum.isNotEmpty
                    ? ' · Định danh: ${AdminPortalViewModel.maskKycIdentifier(rawIdNum)}'
                    : '';
                final isProcessing =
                    _processingVerificationId == verificationId;

                return AdminStudioInnerCard(
                  key: ValueKey('admin-verification-row-$verificationId'),
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AdminStudioAvatar(
                            name: hostName,
                            imageUrl: verificationAvatarUrl,
                            size: 38,
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$hostName (#$verificationId)',
                                  style: AdminStudioTokens.cardTitle,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Loại: ${vType == 'identity' ? 'Định danh (CCCD/CMND)' : vType} · Trạng thái: ${reviewInfo.badgeLabel}$maskedIdNum',
                                  style: AdminStudioTokens.metaCaption,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (reviewInfo.canApproveOrReject)
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ElevatedButton(
                              style: _kCompactPillElevatedStyle,
                              onPressed: !canManageHostApps || isProcessing
                                  ? null
                                  : () => _approveVerification(verificationId),
                              child: const Text('Duyệt xác minh'),
                            ),
                            OutlinedButton(
                              style: _kCompactPillOutlinedStyle,
                              onPressed: !canManageHostApps || isProcessing
                                  ? null
                                  : () => _rejectVerification(verificationId),
                              child: const Text('Từ chối'),
                            ),
                          ],
                        )
                      else
                        _buildVerificationReadOnlyChip(
                          reviewInfo,
                          verificationId: verificationId,
                        ),
                    ],
                  ),
                );
              }).toList(),
            ),
          if (_verificationTotalPages > 1) ...[
            const SizedBox(height: 8),
            _AdminPaginationBar(
              page: _verificationPage,
              totalPages: _verificationTotalPages,
              total: _verificationTotal,
              unitLabel: 'bản ghi xác minh',
              loading: _loadingVerifications,
              onPrev: () {
                setState(() => _verificationPage -= 1);
                _fetchVerifications();
              },
              onNext: () {
                setState(() => _verificationPage += 1);
                _fetchVerifications();
              },
            ),
          ],
        ],
      ),
    );

    return SingleChildScrollView(
      padding: _studioScrollPadding(context),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _buildStatusFilterChip(
                    'pending',
                    'Chờ duyệt',
                    LucideIcons.clock,
                  ),
                  _buildStatusFilterChip(
                    'approved',
                    'Đã duyệt',
                    LucideIcons.circleCheck,
                  ),
                  _buildStatusFilterChip(
                    'rejected',
                    'Từ chối',
                    LucideIcons.circleX,
                  ),
                  _buildStatusFilterChip(
                    'all',
                    'Tất cả',
                    LucideIcons.layers,
                  ),
                ],
              ),
              if (!canManageHostApps) ...[
                const SizedBox(height: 12),
                const AdminStudioInnerCard(
                  warningHighlight: true,
                  padding: EdgeInsets.all(14),
                  child: Text(
                    'Chỉ Quản trị viên (Admin) mới có quyền phê duyệt hoặc từ chối hồ sơ đăng ký Host.',
                    style: AdminStudioTokens.bodyRegular,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                _AdminErrorBanner(
                  message: _error!,
                  isOffline: _isOffline,
                  onRetry: _loadingList ? null : _fetchApplications,
                ),
              ],
              if (_message != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AdminStudioTokens.successTint,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    _message!,
                    style: AdminStudioTokens.bodyRegular.copyWith(
                      color: AdminStudioTokens.successInk,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (MediaQuery.sizeOf(context).width >= 1024)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: listSection),
                    const SizedBox(width: 16),
                    Expanded(flex: 5, child: verificationsSection),
                  ],
                )
              else ...[
                listSection,
                const SizedBox(height: 16),
                verificationsSection,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── 5. PHÂN QUYỀN HỆ THỐNG (/admin/phan-quyen) ──
class _AdminRolesTab extends ConsumerStatefulWidget {
  const _AdminRolesTab();

  @override
  ConsumerState<_AdminRolesTab> createState() => _AdminRolesTabState();
}

class _AdminRolesTabState extends ConsumerState<_AdminRolesTab> {
  static const List<String> _supportedRoles = [
    'guest',
    'host',
    'admin',
  ];

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _listScrollCtrl = ScrollController();
  Timer? _debounce;
  String _debouncedSearch = '';
  String _roleFilter = 'all';
  int _page = 1;
  final int _limit = 50;
  int _total = 0;
  int _totalPages = 1;

  List<Map<String, dynamic>> _users = const [];
  final Map<String, String> _draftRoles = {};
  bool _loading = true;
  String? _error;
  bool _isOffline = false;
  String? _savingUserId;

  @override
  void initState() {
    super.initState();
    _fetchUsers();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _listScrollCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() {
        _debouncedSearch = value.trim();
        _page = 1;
      });
      _fetchUsers();
    });
  }

  Future<void> _fetchUsers({bool preserveError = false}) async {
    setState(() {
      _loading = true;
      if (!preserveError) {
        _error = null;
        _isOffline = false;
      }
    });
    try {
      final paginated =
          await ref.read(adminPortalViewModelProvider).getAdminUsersPaginated(
                page: _page,
                limit: _limit,
                search: _debouncedSearch,
                role: _roleFilter,
              );
      if (!mounted) return;
      final list = AdminModerationPolicy.sortAdminUsers(paginated.items);
      final drafts = <String, String>{};
      for (final u in list) {
        final id = '${u['userId'] ?? u['id'] ?? ''}';
        final role = AdminModerationPolicy.resolvePrimaryRole(u);
        drafts[id] = _supportedRoles.contains(role) ? role : 'guest';
      }
      setState(() {
        _users = list;
        _page = paginated.page;
        _total = paginated.total;
        _totalPages = paginated.totalPages;
        _draftRoles
          ..clear()
          ..addAll(drafts);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể tải phân quyền.',
        );
        _loading = false;
      });
    }
  }

  Future<void> _saveRole(Map<String, dynamic> user) async {
    final userId = '${user['userId'] ?? user['id'] ?? ''}';
    final role = _draftRoles[userId];
    if (userId.isEmpty || role == null || !_supportedRoles.contains(role)) {
      return;
    }

    final actor = ref.read(authNotifierProvider).valueOrNull;
    final isActorAdmin = _isActorAdmin(actor);
    if (!isActorAdmin) {
      setState(() {
        _error = 'Chỉ Quản trị viên (Admin) mới có quyền thay đổi vai trò.';
      });
      return;
    }
    if (actor != null && actor.id == userId && role != 'admin') {
      setState(() {
        _error = 'Bạn không thể tự hạ quyền Admin của chính mình.';
      });
      return;
    }

    setState(() {
      _savingUserId = userId;
      _error = null;
      _isOffline = false;
    });
    try {
      await ref
          .read(adminPortalViewModelProvider)
          .updateAdminUser(userId, {'role': role});
      if (!mounted) return;
      AppToast.show(
        context,
        'Đã cập nhật vai trò người dùng #$userId thành $role.',
        type: AppToastType.success,
      );
      await _fetchUsers();
    } catch (e) {
      if (!mounted) return;
      final status = AdminPortalViewModel.extractStatusCode(e);
      setState(() {
        _isOffline = AdminPortalViewModel.isOfflineError(e);
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể cập nhật vai trò người dùng.',
        );
      });
      if (status == 409) {
        await _fetchUsers(preserveError: true);
      }
    } finally {
      if (mounted) setState(() => _savingUserId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(authNotifierProvider).valueOrNull;
    final canManageRoles = _isActorAdmin(actor);
    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;

    final filterCard = AdminStudioGroupCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _searchCtrl,
            onChanged: _onSearchChanged,
            style: AdminStudioTokens.bodyRegular.copyWith(
              color: AdminStudioTokens.inkPrimary,
            ),
            decoration: AdminStudioTokens.searchPillDecoration(
              hintText: 'Tìm tên, email phân quyền...',
              prefixIcon: LucideIcons.search,
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        _searchCtrl.clear();
                        _onSearchChanged('');
                      },
                      child: const Icon(
                        LucideIcons.x,
                        size: 15,
                        color: AdminStudioTokens.iconMuted,
                      ),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final roleOption in const [
                ('all', 'Tất cả'),
                ('guest', 'Guest'),
                ('host', 'Host'),
                ('admin', 'Admin'),
              ])
                AdminStudioFilterPill(
                  label: roleOption.$2,
                  selected: _roleFilter == roleOption.$1,
                  onTap: _loading
                      ? null
                      : () {
                          if (_roleFilter == roleOption.$1) return;
                          setState(() {
                            _roleFilter = roleOption.$1;
                            _page = 1;
                          });
                          _fetchUsers();
                        },
                ),
            ],
          ),
        ],
      ),
    );

    final countBadge = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 11,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: isDesktop ? AdminStudioTokens.bentoSoftPanel : Colors.white,
        borderRadius: BorderRadius.circular(
          AdminStudioTokens.pillRadius,
        ),
      ),
      child: Text(
        '$_total tài khoản',
        style: AdminStudioTokens.metaCaption.copyWith(
          fontWeight: FontWeight.w500,
          color: AdminStudioTokens.inkPrimary,
        ),
      ),
    );

    final listBody = _loading
        ? const Padding(
            padding: EdgeInsets.all(36),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AdminStudioTokens.obsidian,
                ),
              ),
            ),
          )
        : _users.isEmpty
            ? const AdminStudioInnerCard(
                padding: EdgeInsets.all(32),
                child: Center(
                  child: Text(
                    'Không có người dùng.',
                    style: AdminStudioTokens.cardSubtitle,
                  ),
                ),
              )
            : Column(
                children: AdminModerationPolicy.sortAdminUsers(
                  _users,
                ).map((u) {
                  final userId = '${u['userId'] ?? u['id'] ?? ''}';
                  final name = AdminModerationPolicy.resolveUserDisplayName(
                    u,
                  );
                  final avatarUrl = _resolveAdminUserAvatarUrl(
                    u,
                    actor: actor,
                    userId: userId,
                  );
                  final email = '${u['email'] ?? '-'}';
                  final rawRole = AdminModerationPolicy.resolvePrimaryRole(u);
                  final currentRole =
                      _supportedRoles.contains(rawRole) ? rawRole : 'guest';
                  final draftRole = _draftRoles[userId] ?? currentRole;
                  final isChanged = draftRole != currentRole;

                  final userInfo = Row(
                    children: [
                      AdminStudioAvatar(
                        name: name,
                        imageUrl: avatarUrl,
                        size: 40,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AdminStudioTokens.cardTitle,
                            ),
                            const SizedBox(height: 1),
                            Text(
                              email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AdminStudioTokens.cardSubtitle,
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  Widget buildRoleControls({
                    required bool expandDropdown,
                  }) {
                    final selectedRole = _supportedRoles.contains(draftRole)
                        ? draftRole
                        : 'guest';

                    final dropdownPill = _buildAdminRoleDropdown(
                      selectedRole: selectedRole,
                      isChanged: isChanged,
                      expandDropdown: expandDropdown,
                      onChanged: !canManageRoles
                          ? null
                          : (next) {
                              if (next == null) return;
                              setState(
                                () => _draftRoles[userId] = next,
                              );
                            },
                    );

                    final saveButton = ElevatedButton(
                      style: _kCompactPillElevatedStyle.copyWith(
                        minimumSize: const WidgetStatePropertyAll(
                          Size(66, 40),
                        ),
                        padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                        ),
                        backgroundColor: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.disabled)
                              ? AdminStudioTokens.softCircle
                              : AdminStudioTokens.obsidian,
                        ),
                        foregroundColor: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.disabled)
                              ? AdminStudioTokens.inkSubtle
                              : Colors.white,
                        ),
                        elevation: const WidgetStatePropertyAll(0),
                        side: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.disabled)
                              ? const BorderSide(
                                  color: AdminStudioTokens.bentoCardBorder,
                                )
                              : BorderSide.none,
                        ),
                      ),
                      onPressed: !canManageRoles ||
                              !isChanged ||
                              _savingUserId == userId
                          ? null
                          : () => _saveRole(u),
                      child: Text(
                        _savingUserId == userId ? 'Lưu...' : 'Lưu',
                      ),
                    );

                    final cancelButton = OutlinedButton(
                      style: _kCompactPillOutlinedStyle.copyWith(
                        minimumSize: const WidgetStatePropertyAll(
                          Size(54, 40),
                        ),
                        padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                      ),
                      onPressed: () {
                        setState(() {
                          _draftRoles[userId] = currentRole;
                        });
                      },
                      child: const Text('Hủy'),
                    );

                    return Row(
                      mainAxisSize:
                          expandDropdown ? MainAxisSize.max : MainAxisSize.min,
                      children: [
                        if (expandDropdown)
                          Expanded(child: dropdownPill)
                        else
                          dropdownPill,
                        const SizedBox(width: 8),
                        saveButton,
                        if (isChanged) ...[
                          const SizedBox(width: 6),
                          cancelButton,
                        ],
                      ],
                    );
                  }

                  return AdminStudioInnerCard(
                    key: ValueKey('admin-role-row-$userId'),
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    selected: isChanged,
                    child: LayoutBuilder(
                      builder: (context, rowConstraints) {
                        final textScale =
                            MediaQuery.textScalerOf(context).scale(1);
                        final isStackedRow =
                            rowConstraints.maxWidth < 520 || textScale > 1.25;
                        if (isStackedRow) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              userInfo,
                              const SizedBox(height: 10),
                              buildRoleControls(
                                expandDropdown: true,
                              ),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: userInfo),
                            const SizedBox(width: 12),
                            buildRoleControls(
                              expandDropdown: false,
                            ),
                          ],
                        );
                      },
                    ),
                  );
                }).toList(),
              );

    final paginationBar = (!_loading && (_users.isNotEmpty || _totalPages > 1))
        ? _AdminPaginationBar(
            page: _page,
            totalPages: _totalPages,
            total: _total,
            unitLabel: 'tài khoản',
            loading: _loading,
            onPrev: () {
              setState(() => _page -= 1);
              _fetchUsers();
            },
            onNext: () {
              setState(() => _page += 1);
              _fetchUsers();
            },
          )
        : null;

    if (isDesktop) {
      return Padding(
        padding: _studioScrollPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!canManageRoles)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: AdminStudioInnerCard(
                  warningHighlight: true,
                  padding: EdgeInsets.all(14),
                  child: Text(
                    'Tài khoản của bạn không có quyền Admin để thay đổi vai trò hệ thống.',
                    style: AdminStudioTokens.bodyRegular,
                  ),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _AdminErrorBanner(
                  message: _error!,
                  isOffline: _isOffline,
                  onRetry: _loading ? null : _fetchUsers,
                ),
              ),
            filterCard,
            const SizedBox(height: 14),
            Expanded(
              child: AdminBentoCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Phân quyền tài khoản',
                          style: AdminStudioTokens.sectionTitle,
                        ),
                        countBadge,
                      ],
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: Scrollbar(
                        controller: _listScrollCtrl,
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                          controller: _listScrollCtrl,
                          padding: const EdgeInsets.only(right: 10),
                          child: listBody,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (paginationBar != null) ...[
              const SizedBox(height: 14),
              paginationBar,
            ],
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: _studioScrollPadding(context),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!canManageRoles)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: AdminStudioInnerCard(
                    warningHighlight: true,
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'Tài khoản của bạn không có quyền Admin để thay đổi vai trò hệ thống.',
                      style: AdminStudioTokens.bodyRegular,
                    ),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _AdminErrorBanner(
                    message: _error!,
                    isOffline: _isOffline,
                    onRetry: _loading ? null : _fetchUsers,
                  ),
                ),
              filterCard,
              const SizedBox(height: 14),
              AdminStudioGroupCard(
                title: 'Phân quyền tài khoản',
                trailing: countBadge,
                child: listBody,
              ),
              if (paginationBar != null) ...[
                const SizedBox(height: 14),
                paginationBar,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── 6. QUẢN LÝ PHÍ NỀN TẢNG (/admin/phi-nen-tang) ──
class _AdminPlatformFeeTab extends ConsumerStatefulWidget {
  const _AdminPlatformFeeTab();

  @override
  ConsumerState<_AdminPlatformFeeTab> createState() =>
      _AdminPlatformFeeTabState();
}

class _AdminPlatformFeeTabState extends ConsumerState<_AdminPlatformFeeTab> {
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  String? _success;

  Map<String, dynamic>? _activeFee;
  Map<String, dynamic>? _scheduledFee;
  int _totalPlatformRevenue = 0;
  List<Map<String, dynamic>> _history = const [];

  final TextEditingController _feeCtrl = TextEditingController();
  final TextEditingController _reasonCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadFeeStatus();
  }

  @override
  void dispose() {
    _feeCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFeeStatus() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final data =
          await ref.read(adminPortalViewModelProvider).getPlatformFeeStatus();
      if (!mounted) return;

      setState(() {
        _activeFee = data['activeFee'] as Map<String, dynamic>?;
        _scheduledFee = data['scheduledFee'] as Map<String, dynamic>?;
        _totalPlatformRevenue =
            (data['totalPlatformRevenue'] as num?)?.toInt() ?? 0;
        final rawHist = data['history'];
        if (rawHist is List) {
          _history = rawHist.whereType<Map<String, dynamic>>().toList();
        } else {
          _history = const [];
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể tải trạng thái phí nền tảng.',
        );
      });
    }
  }

  Future<void> _handleSchedule() async {
    final rawFee = double.tryParse(_feeCtrl.text.trim());
    if (rawFee == null || rawFee < 0 || rawFee > 100) {
      setState(() {
        _error = 'Vui lòng nhập tỷ lệ phí hợp lệ từ 0% đến 100%.';
      });
      return;
    }

    final reason = _reasonCtrl.text.trim();

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AdminStudioTokens.cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AdminStudioTokens.modalRadius),
        ),
        title: const Text(
          'Xác nhận điều chỉnh phí',
          style: AdminStudioTokens.sectionTitle,
        ),
        content: Text(
          'Mức phí mới $rawFee% sẽ được lên lịch và chính thức có hiệu lực sau 7 ngày.\n\n'
          'Hệ thống sẽ tự động gửi thông báo (In-app, Push Notification, Email) đến toàn bộ các Host hiện tại.\n\n'
          'Bạn có chắc chắn muốn áp dụng?',
          style: AdminStudioTokens.bodyRegular,
        ),
        actions: [
          OutlinedButton(
            style: _kPillOutlinedStyle,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            style: _kPillElevatedStyle,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Đồng ý & Thông báo'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() {
      _submitting = true;
      _error = null;
      _success = null;
    });

    try {
      await ref.read(adminPortalViewModelProvider).schedulePlatformFeeChange(
            feePct: rawFee,
            reason: reason.isEmpty ? null : reason,
          );
      if (!mounted) return;
      _feeCtrl.clear();
      _reasonCtrl.clear();
      setState(() {
        _submitting = false;
        _success =
            'Đã lên lịch áp dụng phí $rawFee% (hiệu lực sau 7 ngày) và gửi thông báo thành công đến các Host.';
      });
      await _loadFeeStatus();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể lên lịch điều chỉnh phí.',
        );
      });
    }
  }

  Future<void> _handleCancelSchedule() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AdminStudioTokens.cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AdminStudioTokens.modalRadius),
        ),
        title: const Text(
          'Hủy lịch điều chỉnh phí',
          style: AdminStudioTokens.sectionTitle,
        ),
        content: const Text(
          'Bạn có chắc chắn muốn hủy kế hoạch điều chỉnh phí đang chờ kích hoạt này không?',
          style: AdminStudioTokens.bodyRegular,
        ),
        actions: [
          OutlinedButton(
            style: _kPillOutlinedStyle,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Đóng'),
          ),
          ElevatedButton(
            style: _kPillElevatedStyle.copyWith(
              backgroundColor:
                  const WidgetStatePropertyAll(AdminStudioTokens.dangerInk),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Xác nhận hủy'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await ref.read(adminPortalViewModelProvider).cancelScheduledPlatformFee();
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _success = 'Đã hủy lịch điều chỉnh phí thành công.';
      });
      await _loadFeeStatus();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể hủy lịch điều chỉnh phí.',
        );
      });
    }
  }

  String _formatIsoDate(String? iso) {
    if (iso == null || iso.isEmpty) return '—';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  String _formatCountdown(int seconds) {
    if (seconds <= 0) return 'Đang kích hoạt...';
    final days = seconds ~/ 86400;
    final hours = (seconds % 86400) ~/ 3600;
    final mins = (seconds % 3600) ~/ 60;
    if (days > 0) {
      return '$days ngày $hours giờ $mins phút';
    }
    return '$hours giờ $mins phút';
  }

  Widget _buildStatusBadge(String status) {
    final (Color bg, String label) = switch (status) {
      'active' => (AdminStudioTokens.bentoSolidEmerald, 'Đang áp dụng'),
      'scheduled' => (
          AdminStudioTokens.bentoSolidAmber,
          'Đã lên lịch (7 ngày)'
        ),
      'superseded' => (AdminStudioTokens.bentoSolidSlate, 'Hết hiệu lực'),
      _ => (AdminStudioTokens.bentoRoseCta, 'Đã hủy'),
    };

    return AdminSolidBadge(
      label: label,
      backgroundColor: bg,
      minWidth: 108,
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeFeePct = _activeFee?['feePct'] ?? 10;

    return RefreshIndicator(
      color: AdminStudioTokens.obsidian,
      onRefresh: _loadFeeStatus,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: _studioScrollPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              _AdminErrorBanner(message: _error!, onRetry: _loadFeeStatus),
              const SizedBox(height: 14),
            ],
            if (_success != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AdminStudioTokens.successTint,
                  borderRadius:
                      BorderRadius.circular(AdminStudioTokens.cardRadius),
                  border: Border.all(
                    color: AdminStudioTokens.successInk.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.circleCheck,
                      size: 18,
                      color: AdminStudioTokens.successInk,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _success!,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AdminStudioTokens.successInk,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            // 1. KPI Cards + Form (Left) & Audit Timeline (Right) on Desktop
            Builder(
              builder: (ctx) {
                final isDesktopFee = MediaQuery.sizeOf(ctx).width >= 1024;
                final leftFeeColumn = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AdminStudioGroupCard(
                      title: 'Tổng quan phí nền tảng',
                      child: LayoutBuilder(
                        builder: (ctx, constraints) {
                          final isNarrow = constraints.maxWidth < 520 ||
                              MediaQuery.textScalerOf(ctx).scale(1) > 1.35;
                          final cards = [
                            AdminStudioKpiCard(
                              label: 'Phí sàn hiện tại',
                              value: '$activeFeePct%',
                              subtitle: 'Áp dụng chung toàn bộ ứng dụng',
                              icon: LucideIcons.badgePercent,
                            ),
                            AdminStudioKpiCard(
                              label: 'Tổng phí đã thu',
                              value: MoneyFormatter.formatVnd(
                                  _totalPlatformRevenue),
                              subtitle: 'Doanh thu tích lũy nền tảng',
                              icon: LucideIcons.wallet,
                            ),
                          ];

                          if (isNarrow) {
                            return Column(
                              children: [
                                cards[0],
                                const SizedBox(height: 10),
                                cards[1],
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: cards[0]),
                              const SizedBox(width: 10),
                              Expanded(child: cards[1]),
                            ],
                          );
                        },
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 2. Banner Scheduled (nếu có lịch chờ)
                    if (_scheduledFee != null) ...[
                      AdminStudioGroupCard(
                        title: 'Kế hoạch điều chỉnh phí đã được lên lịch',
                        trailing: _buildStatusBadge('scheduled'),
                        child: AdminStudioInnerCard(
                          warningHighlight: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    LucideIcons.calendarClock,
                                    color: AdminStudioTokens.warningInk,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Mức phí mới: ${_scheduledFee!['feePct']}% (Thay đổi từ $activeFeePct%)',
                                      style: AdminStudioTokens.cardTitle,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Thời điểm có hiệu lực: ${_formatIsoDate(_scheduledFee!['effectiveAt']?.toString())}',
                                style: AdminStudioTokens.cardSubtitle,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Thời gian còn lại: ${_formatCountdown((_scheduledFee!['countdownSeconds'] as num?)?.toInt() ?? 0)}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AdminStudioTokens.warningInk,
                                ),
                              ),
                              if (_scheduledFee!['reason'] != null &&
                                  '${_scheduledFee!['reason']}'.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  'Lý do thông báo: ${_scheduledFee!['reason']}',
                                  style: AdminStudioTokens.bodyRegular.copyWith(
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 12,
                                runSpacing: 10,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Text(
                                    'Toàn bộ Host đã được gửi thông báo. Các đơn đặt phòng tạo trước thời điểm hiệu lực vẫn áp dụng mức phí cũ.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AdminStudioTokens.inkSecondary,
                                    ),
                                  ),
                                  OutlinedButton(
                                    onPressed: _submitting
                                        ? null
                                        : _handleCancelSchedule,
                                    style: _kPillOutlinedStyle.copyWith(
                                      foregroundColor:
                                          const WidgetStatePropertyAll(
                                        AdminStudioTokens.dangerInk,
                                      ),
                                      side: const WidgetStatePropertyAll(
                                        BorderSide(
                                            color: AdminStudioTokens.dangerInk),
                                      ),
                                    ),
                                    child: const Text('Hủy lịch'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // 3. Form lên lịch điều chỉnh phí mới
                    AdminStudioGroupCard(
                      title: 'Lên lịch điều chỉnh phí nền tảng mới',
                      child: AdminStudioInnerCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Mức phí mới sẽ có hiệu lực sau đúng 7 ngày và hệ thống sẽ tự động gửi thông báo đến toàn bộ các Host.',
                              style: AdminStudioTokens.cardSubtitle,
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _feeCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              style: AdminStudioTokens.bodyRegular,
                              decoration: _multilineInputDecoration(
                                labelText: 'Tỷ lệ phí mới (%)',
                                hintText: 'Ví dụ: 12',
                              ).copyWith(
                                prefixIcon: const Icon(
                                  LucideIcons.percent,
                                  size: 16,
                                  color: AdminStudioTokens.iconMuted,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _reasonCtrl,
                              maxLines: 2,
                              style: AdminStudioTokens.bodyRegular,
                              decoration: _multilineInputDecoration(
                                labelText: 'Lý do điều chỉnh (gửi đến Host)',
                                hintText:
                                    'Ví dụ: Nâng cấp hạ tầng dịch vụ và mở rộng tính năng hỗ trợ khách...',
                              ).copyWith(
                                prefixIcon: const Icon(
                                  LucideIcons.messageSquare,
                                  size: 16,
                                  color: AdminStudioTokens.iconMuted,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Align(
                              alignment: Alignment.centerRight,
                              child: ElevatedButton.icon(
                                style: _kPillElevatedStyle,
                                onPressed:
                                    (_submitting || _scheduledFee != null)
                                        ? null
                                        : _handleSchedule,
                                icon: _submitting
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(LucideIcons.send, size: 16),
                                label: Text(
                                  _scheduledFee != null
                                      ? 'Đang có lịch chờ'
                                      : 'Lên lịch áp dụng (Sau 7 ngày) & Thông báo',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );

                // 4. Lịch sử thay đổi phí (Audit Timeline)
                final historyCard = AdminStudioGroupCard(
                  title: 'Lịch sử thay đổi phí nền tảng',
                  child: _loading
                      ? const AdminStudioInnerCard(
                          child: Center(
                            child: Padding(
                              padding: EdgeInsets.all(20),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AdminStudioTokens.obsidian,
                              ),
                            ),
                          ),
                        )
                      : _history.isEmpty
                          ? const AdminStudioInnerCard(
                              child: Padding(
                                padding: EdgeInsets.all(16),
                                child: Center(
                                  child: Text(
                                    'Chưa có lịch sử thay đổi.',
                                    style: AdminStudioTokens.cardSubtitle,
                                  ),
                                ),
                              ),
                            )
                          : Column(
                              children: [
                                for (var idx = 0;
                                    idx < _history.length;
                                    idx++) ...[
                                  if (idx > 0)
                                    const Divider(
                                      height: 1,
                                      thickness: 1,
                                      color: AdminStudioTokens.bentoCardBorder,
                                    ),
                                  Builder(
                                    builder: (ctx) {
                                      final item = _history[idx];
                                      final fee = item['feePct'] ?? 0;
                                      final status = '${item['status']}';
                                      final effectiveAt = _formatIsoDate(
                                        item['effectiveAt']?.toString(),
                                      );
                                      final reason = item['reason'];

                                      return Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                          horizontal: 4,
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            Container(
                                              width: 42,
                                              height: 42,
                                              padding: const EdgeInsets.all(5),
                                              decoration: const BoxDecoration(
                                                color: AdminStudioTokens
                                                    .softCircle,
                                                shape: BoxShape.circle,
                                              ),
                                              child: Center(
                                                child: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  child: Text(
                                                    '$fee%',
                                                    maxLines: 1,
                                                    style: const TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: AdminStudioTokens
                                                          .inkPrimary,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Mức phí: $fee%',
                                                    style: AdminStudioTokens
                                                        .cardTitle,
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    'Thời điểm hiệu lực: $effectiveAt',
                                                    style: AdminStudioTokens
                                                        .cardSubtitle,
                                                  ),
                                                  if (reason != null &&
                                                      '$reason'.isNotEmpty) ...[
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      'Ghi chú: $reason',
                                                      style: AdminStudioTokens
                                                          .bodyRegular
                                                          .copyWith(
                                                        fontSize: 12,
                                                        fontStyle:
                                                            FontStyle.italic,
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                maxWidth: 132,
                                              ),
                                              child: _buildStatusBadge(status),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ],
                            ),
                );

                if (isDesktopFee) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: leftFeeColumn),
                      const SizedBox(width: 16),
                      Expanded(flex: 6, child: historyCard),
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    leftFeeColumn,
                    const SizedBox(height: 14),
                    historyCard,
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ── 8. DUYỆT CHI TRẢ & HOÀN TIỀN (/admin/chi-tra) ──
class _AdminDisbursementsTab extends ConsumerStatefulWidget {
  const _AdminDisbursementsTab();

  @override
  ConsumerState<_AdminDisbursementsTab> createState() =>
      _AdminDisbursementsTabState();
}

class _AdminDisbursementsTabState
    extends ConsumerState<_AdminDisbursementsTab> {
  String _activeSubTab = 'payouts'; // 'payouts' or 'refunds'
  String _payoutFilter = 'all';
  String _refundFilter = 'all';
  int _payoutPage = 1;
  int _payoutTotalPages = 1;
  int _payoutTotal = 0;
  int _refundPage = 1;
  int _refundTotalPages = 1;
  int _refundTotal = 0;
  static const int _pageLimit = 20;

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _payouts = const [];
  List<Map<String, dynamic>> _refunds = const [];
  int _systemRevenueVnd = 0;
  final Set<String> _processingIds = {};

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  // Giải thuật trích xuất thông tin tài khoản thụ hưởng thống nhất cho Payout (hỗ trợ cả trường phẳng và object lồng `payoutAccount`/`host`).
  ({
    String hostName,
    String bankName,
    String accountName,
    String accountNumberMasked,
  }) _resolvePayoutRecipient(Map<String, dynamic> payout) {
    final account = payout['payoutAccount'] is Map
        ? Map<String, dynamic>.from(payout['payoutAccount'] as Map)
        : const <String, dynamic>{};
    final host = payout['host'] is Map
        ? Map<String, dynamic>.from(payout['host'] as Map)
        : const <String, dynamic>{};
    final hostName = (payout['hostName'] ??
            host['fullName'] ??
            host['name'] ??
            'Host #${payout['hostId'] ?? ''}')
        .toString()
        .trim();
    final bankName = (payout['bankName'] ??
            account['bankName'] ??
            account['bankShortName'] ??
            'Ngân hàng')
        .toString()
        .trim();
    final accountName = (payout['accountName'] ??
            payout['accountHolderName'] ??
            account['accountHolderName'] ??
            account['accountName'] ??
            '')
        .toString()
        .trim();
    final accountNumberMasked = (payout['accountNumberMasked'] ??
            account['accountNumberMasked'] ??
            payout['accountNumber'] ??
            account['accountNumber'] ??
            '')
        .toString()
        .trim();
    return (
      hostName: hostName.isEmpty ? 'Host' : hostName,
      bankName: bankName.isEmpty ? 'Ngân hàng' : bankName,
      accountName: accountName,
      accountNumberMasked: accountNumberMasked,
    );
  }

  // Giải thuật tải độc lập 3 nguồn dữ liệu tài chính (Chi trả Host, Hoàn tiền Khách, Quỹ nền tảng):
  // Tách riêng từng yêu cầu với try/catch độc lập để lỗi tạm thời ở một phân hệ không chặn hiển thị tab còn lại,
  // đồng thời chuẩn hóa thông báo lỗi tiếng Việt qua `AdminPortalViewModel.extractErrorMessage` tránh lộ `DioException`.
  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final vm = ref.read(adminPortalViewModelProvider);
    final payoutQueryStatus = _payoutFilter == 'all' ? null : _payoutFilter;
    final refundQueryStatus = _refundFilter == 'all' ? null : _refundFilter;

    AdminPaginatedResult<Map<String, dynamic>>? payoutResult;
    AdminPaginatedResult<Map<String, dynamic>>? refundResult;
    Object? payoutError;
    Object? refundError;
    int systemBalance = _systemRevenueVnd;

    await Future.wait<void>([
      () async {
        try {
          payoutResult = await vm.getAdminHostPayoutsPaginated(
            status: payoutQueryStatus,
            page: _payoutPage,
            limit: _pageLimit,
          );
        } catch (e) {
          payoutError = e;
        }
      }(),
      () async {
        try {
          refundResult = await vm.getAdminRefundsPaginated(
            status: refundQueryStatus,
            page: _refundPage,
            limit: _pageLimit,
          );
        } catch (e) {
          refundError = e;
        }
      }(),
      () async {
        try {
          systemBalance = await vm.getAdminTreasuryBalance();
        } catch (_) {}
      }(),
    ]);

    if (!mounted) return;
    final activeError =
        _activeSubTab == 'payouts' ? payoutError : refundError;
    setState(() {
      if (payoutResult != null) {
        _payouts = payoutResult!.items;
        _payoutPage = payoutResult!.page;
        _payoutTotalPages = payoutResult!.totalPages;
        _payoutTotal = payoutResult!.total;
      }
      if (refundResult != null) {
        _refunds = refundResult!.items;
        _refundPage = refundResult!.page;
        _refundTotalPages = refundResult!.totalPages;
        _refundTotal = refundResult!.total;
      }
      _systemRevenueVnd = systemBalance;
      _loading = false;
      _error = activeError != null
          ? AdminPortalViewModel.extractErrorMessage(
              activeError,
              'Không thể tải dữ liệu chi trả & hoàn tiền.',
            )
          : null;
    });
  }

  Future<void> _disburseHostPayout(Map<String, dynamic> payout) async {
    final payoutId = '${payout['payoutId'] ?? payout['id'] ?? ''}';
    final amount = double.tryParse('${payout['amount'] ?? 0}') ?? 0;
    final recipient = _resolvePayoutRecipient(payout);
    final bankName = recipient.bankName;
    final accName = recipient.accountName;
    final accNumber = recipient.accountNumberMasked;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceBase,
        shape: const RoundedRectangleBorder(
          borderRadius: AppRadii.roundedModal,
          side: BorderSide(color: AppColors.border),
        ),
        title: const Row(
          children: [
            Icon(LucideIcons.arrowUpRight, color: AppColors.primary, size: 20),
            SizedBox(width: 8),
            Text(
              'Xác nhận giải ngân Napas 24/7',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Lệnh chi trả Payout #$payoutId đã được phê duyệt (Bước 2). Xác nhận giải ngân cho ${recipient.hostName}?',
              style:
                  const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surfaceBase,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Số tiền: ${MoneyFormatter.formatVnd(amount.round())}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Chủ nhà: ${recipient.hostName}',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Ngân hàng: $bankName',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textPrimary),
                  ),
                  if (accName.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Chủ TK: $accName',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textPrimary),
                    ),
                  ],
                  if (accNumber.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'STK: $accNumber',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textMuted),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Row(
              children: [
                Icon(LucideIcons.shieldCheck,
                    size: 14, color: AppColors.textSecondary),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Giao dịch được xử lý tự động qua Napas 24/7.',
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy',
                style: TextStyle(color: AppColors.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.textInverse,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Giải ngân ngay'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _processingIds.add(payoutId));
    try {
      final vm = ref.read(adminPortalViewModelProvider);
      final result = await vm.disburseHostPayout(payoutId);
      if (!mounted) return;

      final transferRef = (result['disbursement']?['transferReference'] ??
              result['transferReference'] ??
              'Thành công')
          .toString();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Duyệt chi trả thành công qua Napas 24/7! (Mã FT: $transferRef)',
          ),
          backgroundColor: AppColors.successGreen,
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi khi duyệt chi trả: $e'),
          backgroundColor: AppColors.errorRed,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _processingIds.remove(payoutId));
      }
    }
  }

  // Giải thuật thực thi Bước 2 (phê duyệt độc lập) và Bước 3 (ghi nhận mã chuyển khoản FT) của quy trình Maker-Checker (`TC-093`).
  Future<void> _approveHostPayoutStep2(Map<String, dynamic> payout) async {
    final payoutId = '${payout['payoutId'] ?? payout['id'] ?? ''}';
    if (payoutId.isEmpty) return;
    setState(() => _processingIds.add(payoutId));
    try {
      await ref.read(adminPortalViewModelProvider).approveHostPayout(payoutId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã duyệt lệnh chi trả Payout #$payoutId (Bước 2).'),
          backgroundColor: AppColors.successGreen,
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AdminPortalViewModel.extractErrorMessage(
              e,
              'Không thể duyệt lệnh chi trả.',
            ),
          ),
          backgroundColor: AppColors.errorRed,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _processingIds.remove(payoutId));
      }
    }
  }

  Future<void> _markHostPayoutPaidStep3(Map<String, dynamic> payout) async {
    final payoutId = '${payout['payoutId'] ?? payout['id'] ?? ''}';
    if (payoutId.isEmpty) return;
    final transferRef = await showMarkPayoutPaidDialog(
      context: context,
      payoutId: payoutId,
    );
    if (transferRef == null || !mounted) return;
    setState(() => _processingIds.add(payoutId));
    try {
      await ref
          .read(adminPortalViewModelProvider)
          .markHostPayoutPaid(payoutId, transferRef);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Đã xác nhận chuyển khoản Payout #$payoutId (Mã FT: $transferRef).',
          ),
          backgroundColor: AppColors.successGreen,
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AdminPortalViewModel.extractErrorMessage(
              e,
              'Không thể xác nhận chuyển khoản.',
            ),
          ),
          backgroundColor: AppColors.errorRed,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _processingIds.remove(payoutId));
      }
    }
  }

  Future<void> _rejectHostPayout(Map<String, dynamic> payout) async {
    final payoutId = '${payout['payoutId'] ?? payout['id'] ?? ''}';
    final reasonController = TextEditingController();
    String? confirmedReason;

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceBase,
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadii.roundedModal,
            side: BorderSide(color: AppColors.border),
          ),
          title: const Text(
            'Từ chối yêu cầu rút tiền',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Nhập lý do từ chối yêu cầu rút tiền Payout #$payoutId để thông báo cho Host:',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                decoration: const InputDecoration(
                  hintText: 'Lý do từ chối (bắt buộc)...',
                  border: OutlineInputBorder(),
                ),
                maxLines: 2,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Hủy',
                  style: TextStyle(color: AppColors.textSecondary)),
            ),
            ElevatedButton(
              onPressed: () {
                if (reasonController.text.trim().isEmpty) return;
                Navigator.of(ctx).pop(true);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.textStrong,
                foregroundColor: AppColors.textInverse,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text('Xác nhận từ chối'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        confirmedReason = reasonController.text.trim();
      }
    } finally {
      reasonController.dispose();
    }

    if (confirmedReason == null || confirmedReason.isEmpty || !mounted) return;

    setState(() => _processingIds.add(payoutId));
    try {
      final vm = ref.read(adminPortalViewModelProvider);
      await vm.rejectHostPayout(payoutId, confirmedReason);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã từ chối đơn rút tiền thành công.'),
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi khi từ chối đơn: $e'),
          backgroundColor: AppColors.errorRed,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _processingIds.remove(payoutId));
      }
    }
  }

  // Giải thuật duyệt hoàn tiền hỗ trợ nhập/bổ sung thông tin ngân hàng nhận tiền khi hồ sơ thiếu và trích xuất đúng mã FT từ `disbursement.transferReference ?? refund.providerRef`.
  Future<void> _approveRefund(Map<String, dynamic> refund) async {
    final refundId = '${refund['refundId'] ?? refund['id'] ?? ''}';
    final amount = double.tryParse('${refund['amount'] ?? 0}') ?? 0;
    final bankNameCtrl = TextEditingController(
      text: (refund['bankName'] ?? '').toString().trim(),
    );
    final accNumberCtrl = TextEditingController(
      text: (refund['accountNumber'] ?? '').toString().trim(),
    );
    final accNameCtrl = TextEditingController(
      text: (refund['accountName'] ?? '').toString().trim(),
    );
    String? bankNameVal;
    String? accNumberVal;
    String? accNameVal;

    try {
      String? fieldError;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            backgroundColor: AppColors.surfaceBase,
            shape: const RoundedRectangleBorder(
              borderRadius: AppRadii.roundedModal,
              side: BorderSide(color: AppColors.border),
            ),
            title: const Row(
              children: [
                Icon(
                  LucideIcons.arrowUpRight,
                  color: AppColors.primary,
                  size: 20,
                ),
                SizedBox(width: 8),
                Text(
                  'Xác nhận duyệt & hoàn tiền',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Duyệt hoàn tiền cho đơn Refund #$refundId (${MoneyFormatter.formatVnd(amount.round())}). Kiểm tra hoặc bổ sung thông tin ngân hàng nhận tiền trước khi chuyển.',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (fieldError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      fieldError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.errorRed,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: bankNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Ngân hàng nhận hoàn tiền *',
                      hintText: 'VD: Vietcombank',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: accNumberCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Số tài khoản *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: accNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tên chủ tài khoản *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Row(
                    children: [
                      Icon(
                        LucideIcons.shieldCheck,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Chuyển tiền tự động Napas 24/7 tức thì.',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text(
                  'Hủy',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
              ElevatedButton(
                onPressed: () {
                  if (bankNameCtrl.text.trim().isEmpty ||
                      accNumberCtrl.text.trim().isEmpty ||
                      accNameCtrl.text.trim().isEmpty) {
                    setModalState(() {
                      fieldError =
                          'Vui lòng nhập đầy đủ Ngân hàng, Số tài khoản và Tên chủ tài khoản.';
                    });
                    return;
                  }
                  Navigator.of(ctx).pop(true);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.textInverse,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text('Duyệt & Hoàn tiền ngay'),
              ),
            ],
          ),
        ),
      );
      if (confirmed == true) {
        bankNameVal = bankNameCtrl.text.trim();
        accNumberVal = accNumberCtrl.text.trim();
        accNameVal = accNameCtrl.text.trim();
      }
    } finally {
      bankNameCtrl.dispose();
      accNumberCtrl.dispose();
      accNameCtrl.dispose();
    }

    if (bankNameVal == null || !mounted) return;

    setState(() => _processingIds.add(refundId));
    try {
      final vm = ref.read(adminPortalViewModelProvider);
      final result = await vm.approveRefund(
        refundId,
        bankName: bankNameVal,
        accountNumber: accNumberVal,
        accountName: accNameVal,
      );
      if (!mounted) return;

      final transferRef = (result['disbursement']?['transferReference'] ??
              result['refund']?['providerRef'] ??
              result['refund']?['transferReference'] ??
              result['transferReference'] ??
              'Thành công')
          .toString();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Đã duyệt hoàn tiền qua Napas 24/7 thành công! (Mã FT: $transferRef)',
          ),
          backgroundColor: AppColors.successGreen,
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi khi duyệt hoàn tiền: $e'),
          backgroundColor: AppColors.errorRed,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _processingIds.remove(refundId));
      }
    }
  }

  Future<void> _rejectRefund(Map<String, dynamic> refund) async {
    final refundId = '${refund['refundId'] ?? refund['id'] ?? ''}';
    final reasonController = TextEditingController();
    String? confirmedReason;

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceBase,
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadii.roundedModal,
            side: BorderSide(color: AppColors.border),
          ),
          title: const Text(
            'Từ chối hoàn tiền',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Nhập lý do từ chối yêu cầu hoàn tiền Refund #$refundId:',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                decoration: const InputDecoration(
                  hintText: 'Lý do từ chối (bắt buộc)...',
                  border: OutlineInputBorder(),
                ),
                maxLines: 2,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text(
                'Hủy',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                if (reasonController.text.trim().isEmpty) return;
                Navigator.of(ctx).pop(true);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.textStrong,
                foregroundColor: AppColors.textInverse,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text('Xác nhận từ chối'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        confirmedReason = reasonController.text.trim();
      }
    } finally {
      reasonController.dispose();
    }

    if (confirmedReason == null || confirmedReason.isEmpty || !mounted) return;

    setState(() => _processingIds.add(refundId));
    try {
      final vm = ref.read(adminPortalViewModelProvider);
      await vm.rejectRefund(refundId, confirmedReason);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã từ chối yêu cầu hoàn tiền.'),
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi khi từ chối hoàn tiền: $e'),
          backgroundColor: AppColors.errorRed,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _processingIds.remove(refundId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingPayouts = _payouts
        .where((p) =>
            '${p['status']}'.toLowerCase() == 'pending' ||
            '${p['status']}'.toLowerCase() == 'approved')
        .toList();
    final pendingRefunds = _refunds
        .where((r) => '${r['status']}'.toLowerCase() == 'pending')
        .toList();

    double totalPendingPayoutAmount = 0;
    for (final p in pendingPayouts) {
      totalPendingPayoutAmount += (double.tryParse('${p['amount'] ?? 0}') ?? 0);
    }

    double totalPendingRefundAmount = 0;
    for (final r in pendingRefunds) {
      totalPendingRefundAmount += (double.tryParse('${r['amount'] ?? 0}') ?? 0);
    }

    final filteredPayouts = _payouts.where((p) {
      if (_payoutFilter == 'all') return true;
      final st = '${p['status']}'.toLowerCase();
      if (_payoutFilter == 'rejected' || _payoutFilter == 'cancelled') {
        return st == 'rejected' || st == 'cancelled' || st == 'failed';
      }
      return st == _payoutFilter;
    }).toList();

    final filteredRefunds = _refunds.where((r) {
      if (_refundFilter == 'all') return true;
      final st = '${r['status']}'.toLowerCase();
      if (_refundFilter == 'completed' || _refundFilter == 'succeeded') {
        return st == 'completed' || st == 'succeeded';
      }
      if (_refundFilter == 'cancelled' || _refundFilter == 'rejected') {
        return st == 'cancelled' || st == 'rejected' || st == 'failed';
      }
      return st == _refundFilter;
    }).toList();

    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;
    return RefreshIndicator(
      onRefresh: _loadData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: _studioScrollPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isDesktop)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Duyệt chi trả & Hoàn tiền (Napas 24/7)',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: AdminStudioTokens.bentoSolidDark,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Phê duyệt và chuyển tiền tự động Napas 24/7',
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xFF6B7684),
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      border:
                          Border.all(color: AdminStudioTokens.bentoCardBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () =>
                              setState(() => _activeSubTab = 'payouts'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: _activeSubTab == 'payouts'
                                  ? AdminStudioTokens.bentoSolidDark
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Chi trả Host (${pendingPayouts.length})',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: _activeSubTab == 'payouts'
                                    ? Colors.white
                                    : AdminStudioTokens.bentoNavInk,
                              ),
                            ),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () =>
                              setState(() => _activeSubTab = 'refunds'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: _activeSubTab == 'refunds'
                                  ? AdminStudioTokens.bentoSolidDark
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Hoàn tiền Khách (${pendingRefunds.length})',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: _activeSubTab == 'refunds'
                                    ? Colors.white
                                    : AdminStudioTokens.bentoNavInk,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            else ...[
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Duyệt chi trả & Hoàn tiền',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Phê duyệt và chuyển tiền tự động Napas 24/7',
                    style:
                        TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // SUB-TAB SWITCHER
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surfaceBase,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildSubTabButton(
                        id: 'payouts',
                        label: 'Rút tiền Host (${pendingPayouts.length})',
                        icon: LucideIcons.wallet,
                        isActive: _activeSubTab == 'payouts',
                        onTap: () => setState(() => _activeSubTab = 'payouts'),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _buildSubTabButton(
                        id: 'refunds',
                        label: 'Hoàn tiền Khách (${pendingRefunds.length})',
                        icon: LucideIcons.rotateCcw,
                        isActive: _activeSubTab == 'refunds',
                        onTap: () => setState(() => _activeSubTab = 'refunds'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),

            // KPI CARDS
            Row(
              children: [
                Expanded(
                  child: AdminBentoCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _activeSubTab == 'payouts'
                              ? 'Đơn rút chờ duyệt'
                              : 'Đơn hoàn chờ duyệt',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF6B7684),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _activeSubTab == 'payouts'
                              ? '${pendingPayouts.length} đơn'
                              : '${pendingRefunds.length} đơn',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: AdminStudioTokens.bentoSolidDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: AdminBentoCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _activeSubTab == 'payouts'
                              ? 'Tổng tiền cần chi'
                              : 'Tổng tiền cần hoàn',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF6B7684),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _activeSubTab == 'payouts'
                              ? (totalPendingPayoutAmount > 0
                                  ? MoneyFormatter.formatVnd(
                                      totalPendingPayoutAmount.round())
                                  : '0 đ')
                              : (totalPendingRefundAmount > 0
                                  ? MoneyFormatter.formatVnd(
                                      totalPendingRefundAmount.round())
                                  : '0 đ'),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: AdminStudioTokens.bentoRoseCta,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: AdminBentoCard(
                    padding: const EdgeInsets.all(18),
                    backgroundColor: AdminStudioTokens.bentoSolidDark,
                    borderColor: AdminStudioTokens.bentoSolidDark,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Tổng tiền hệ thống đang có',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFD1D5DB),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          MoneyFormatter.formatExactVndStatic(
                              _systemRevenueVnd),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_error != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surfaceBase,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Text(_error!,
                        style: const TextStyle(color: AppColors.errorRed)),
                    const SizedBox(height: 8),
                    ElevatedButton(
                      onPressed: _loadData,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              )
            else if (_activeSubTab == 'payouts') ...[
              // PAYOUTS VIEW
              AdminPayoutMakerCheckerBar(
                onCreateBatch: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final created = await showCreateAdminPayoutBatchDialog(
                    context: context,
                    viewModel: ref.read(adminPortalViewModelProvider),
                  );
                  if (created && mounted) {
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('Đã khởi tạo lô chi trả mới thành công.'),
                      ),
                    );
                    await _loadData();
                  }
                },
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildFilterChip('Tất cả', 'all', _payoutFilter, (val) {
                    setState(() {
                      _payoutFilter = val;
                      _payoutPage = 1;
                    });
                    _loadData();
                  }),
                  _buildFilterChip('Chờ duyệt', 'pending', _payoutFilter,
                      (val) {
                    setState(() {
                      _payoutFilter = val;
                      _payoutPage = 1;
                    });
                    _loadData();
                  }),
                  _buildFilterChip('Đã duyệt', 'approved', _payoutFilter,
                      (val) {
                    setState(() {
                      _payoutFilter = val;
                      _payoutPage = 1;
                    });
                    _loadData();
                  }),
                  _buildFilterChip('Đã chi tiền', 'paid', _payoutFilter, (val) {
                    setState(() {
                      _payoutFilter = val;
                      _payoutPage = 1;
                    });
                    _loadData();
                  }),
                  _buildFilterChip('Từ chối', 'rejected', _payoutFilter, (val) {
                    setState(() {
                      _payoutFilter = val;
                      _payoutPage = 1;
                    });
                    _loadData();
                  }),
                ],
              ),
              const SizedBox(height: 12),
              if (filteredPayouts.isEmpty)
                _buildEmptyState('Không có yêu cầu rút tiền nào trong mục này.')
              else ...[
                ...filteredPayouts.map((p) => _buildPayoutCard(p)),
                if (_payoutTotalPages > 1) ...[
                  const SizedBox(height: 8),
                  _AdminPaginationBar(
                    page: _payoutPage,
                    totalPages: _payoutTotalPages,
                    total: _payoutTotal,
                    unitLabel: 'lệnh chi trả',
                    loading: _loading,
                    onPrev: () {
                      setState(() => _payoutPage -= 1);
                      _loadData();
                    },
                    onNext: () {
                      setState(() => _payoutPage += 1);
                      _loadData();
                    },
                  ),
                ],
              ],
            ] else ...[
              // REFUNDS VIEW
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildFilterChip('Tất cả', 'all', _refundFilter, (val) {
                    setState(() {
                      _refundFilter = val;
                      _refundPage = 1;
                    });
                    _loadData();
                  }),
                  _buildFilterChip('Chờ duyệt', 'pending', _refundFilter,
                      (val) {
                    setState(() {
                      _refundFilter = val;
                      _refundPage = 1;
                    });
                    _loadData();
                  }),
                  _buildFilterChip('Đã hoàn tiền', 'succeeded', _refundFilter,
                      (val) {
                    setState(() {
                      _refundFilter = val;
                      _refundPage = 1;
                    });
                    _loadData();
                  }),
                  _buildFilterChip('Từ chối', 'cancelled', _refundFilter,
                      (val) {
                    setState(() {
                      _refundFilter = val;
                      _refundPage = 1;
                    });
                    _loadData();
                  }),
                ],
              ),
              const SizedBox(height: 12),
              if (filteredRefunds.isEmpty)
                _buildEmptyState(
                    'Không có yêu cầu hoàn tiền nào trong mục này.')
              else ...[
                ...filteredRefunds.map((r) => _buildRefundCard(r)),
                if (_refundTotalPages > 1) ...[
                  const SizedBox(height: 8),
                  _AdminPaginationBar(
                    page: _refundPage,
                    totalPages: _refundTotalPages,
                    total: _refundTotal,
                    unitLabel: 'yêu cầu hoàn tiền',
                    loading: _loading,
                    onPrev: () {
                      setState(() => _refundPage -= 1);
                      _loadData();
                    },
                    onNext: () {
                      setState(() => _refundPage += 1);
                      _loadData();
                    },
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSubTabButton({
    required String id,
    required String label,
    required IconData icon,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primary : AppColors.surfaceBase,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 15,
              color: isActive ? AppColors.textInverse : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                color: isActive ? AppColors.textInverse : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip(
    String label,
    String value,
    String current,
    ValueChanged<String> onSelected,
  ) {
    final isSelected = value == current;
    return InkWell(
      onTap: () => onSelected(value),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.textStrong : AppColors.surfaceBase,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
              color: isSelected ? AppColors.textStrong : AppColors.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? AppColors.textInverse : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(String msg) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppColors.surfaceBase,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Center(
        child: Column(
          children: [
            const Icon(LucideIcons.inbox, size: 28, color: AppColors.textMuted),
            const SizedBox(height: 8),
            Text(msg,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }

  // Giải thuật hiển thị thẻ chi trả kèm kiểm soát chéo Maker-Checker trên giao diện:
  // 1. Trạng thái `pending`: CHỈ hiển thị nút `Duyệt lệnh` (Bước 2 - Checker), ẩn nút `Giải ngân Napas 24/7`; khóa nếu Admin hiện tại là `createdByUserId`.
  // 2. Trạng thái `approved`: CHỈ hiển thị nút `Xác nhận chuyển (FT)` / `Giải ngân Napas 24/7` (Bước 3); khóa nếu Admin hiện tại là `createdByUserId` hoặc `approvedByUserId`.
  Widget _buildPayoutCard(Map<String, dynamic> payout) {
    final payoutId = '${payout['payoutId'] ?? payout['id'] ?? ''}';
    final amount = double.tryParse('${payout['amount'] ?? 0}') ?? 0;
    final status = '${payout['status'] ?? 'pending'}'.toLowerCase();
    final recipient = _resolvePayoutRecipient(payout);
    final bankName = recipient.bankName;
    final accName = recipient.accountName;
    final accNumber = recipient.accountNumberMasked;
    final hostName = recipient.hostName;
    final transferRef = (payout['transferReference'] ?? '').toString();
    final isProcessing = _processingIds.contains(payoutId);

    final actorUserId =
        ref.watch(authNotifierProvider).valueOrNull?.id.trim() ?? '';
    final createdById =
        '${payout['createdByUserId'] ?? payout['created_by_user_id'] ?? payout['requestedByUserId'] ?? ''}'
            .trim();
    final approvedById =
        '${payout['approvedByUserId'] ?? payout['approved_by_user_id'] ?? ''}'
            .trim();
    final isMakerSelf = actorUserId.isNotEmpty &&
        createdById.isNotEmpty &&
        actorUserId == createdById;
    final isApproverSelf = actorUserId.isNotEmpty &&
        approvedById.isNotEmpty &&
        actorUserId == approvedById;
    final cannotApproveOwnBatch = status == 'pending' && isMakerSelf;
    final cannotDisburseOwnBatch =
        status == 'approved' && (isMakerSelf || isApproverSelf);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceBase,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Payout #$payoutId',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary),
              ),
              _buildStatusBadge(status),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            MoneyFormatter.formatVnd(amount.round()),
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.primary),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceBase,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.textStrong,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    bankName.length > 6
                        ? bankName.substring(0, 6).toUpperCase()
                        : bankName.toUpperCase(),
                    style: const TextStyle(
                      color: AppColors.textInverse,
                      fontSize: 11,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        accName.isNotEmpty ? '$accName ($hostName)' : hostName,
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary),
                      ),
                      Text(
                        accNumber.isNotEmpty
                            ? '$bankName · STK: $accNumber'
                            : bankName,
                        style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                            fontFamily: 'monospace'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (transferRef.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Mã chuyển khoản Napas: $transferRef',
              style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.successGreen,
                  fontWeight: FontWeight.w600),
            ),
          ],
          if (cannotApproveOwnBatch || cannotDisburseOwnBatch) ...[
            const SizedBox(height: 8),
            Text(
              cannotApproveOwnBatch
                  ? 'Maker-Checker: Quản trị viên tạo lô không được tự duyệt lệnh này.'
                  : 'Maker-Checker: Cần Quản trị viên độc lập khác thực hiện giải ngân.',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (status == 'pending' || status == 'approved') ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton(
                  onPressed:
                      isProcessing ? null : () => _rejectHostPayout(payout),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textStrong,
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,
                      vertical: AppSpacing.s8,
                    ),
                    minimumSize: const Size(0, AppSpacing.touchMin),
                  ),
                  child: const Text('Từ chối'),
                ),
                if (status == 'pending')
                  Tooltip(
                    message: cannotApproveOwnBatch
                        ? 'Người lập lô không thể tự duyệt theo quy trình Maker-Checker'
                        : 'Phê duyệt lệnh chi trả (Bước 2 - Checker)',
                    child: ElevatedButton.icon(
                      key: Key('admin_payout_approve_btn_$payoutId'),
                      onPressed: (isProcessing || cannotApproveOwnBatch)
                          ? null
                          : () => _approveHostPayoutStep2(payout),
                      icon: const Icon(LucideIcons.shieldCheck, size: 14),
                      label: const Text('Duyệt lệnh'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.textInverse,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s16,
                          vertical: AppSpacing.s8,
                        ),
                        minimumSize: const Size(0, AppSpacing.touchMin),
                      ),
                    ),
                  ),
                if (status == 'approved') ...[
                  Tooltip(
                    message: cannotDisburseOwnBatch
                        ? 'Cần Admin độc lập khác xác nhận chuyển khoản (Maker-Checker)'
                        : 'Nhập mã giao dịch FT sau khi chuyển khoản thủ công',
                    child: OutlinedButton.icon(
                      key: Key('admin_payout_mark_paid_btn_$payoutId'),
                      onPressed: (isProcessing || cannotDisburseOwnBatch)
                          ? null
                          : () => _markHostPayoutPaidStep3(payout),
                      icon: const Icon(LucideIcons.check, size: 14),
                      label: const Text('Xác nhận chuyển (FT)'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.successGreen,
                        side: const BorderSide(color: AppColors.successGreen),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s16,
                          vertical: AppSpacing.s8,
                        ),
                        minimumSize: const Size(0, AppSpacing.touchMin),
                      ),
                    ),
                  ),
                  Tooltip(
                    message: cannotDisburseOwnBatch
                        ? 'Cần Admin độc lập khác giải ngân (Maker-Checker)'
                        : 'Kích hoạt chuyển khoản tự động Napas 24/7',
                    child: ElevatedButton.icon(
                      key: Key('admin_payout_disburse_btn_$payoutId'),
                      onPressed: (isProcessing || cannotDisburseOwnBatch)
                          ? null
                          : () => _disburseHostPayout(payout),
                      icon: const Icon(LucideIcons.arrowUpRight, size: 14),
                      label: isProcessing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: AppColors.textInverse))
                          : const Text('Giải ngân Napas 24/7'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.textInverse,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s16,
                          vertical: AppSpacing.s8,
                        ),
                        minimumSize: const Size(0, AppSpacing.touchMin),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRefundCard(Map<String, dynamic> refund) {
    final refundId = '${refund['refundId'] ?? refund['id'] ?? ''}';
    final bookingId = '${refund['bookingId'] ?? ''}';
    final amount = double.tryParse('${refund['amount'] ?? 0}') ?? 0;
    final status = '${refund['status'] ?? 'pending'}'.toLowerCase();
    final bankName = (refund['bankName'] ?? 'Ngân hàng').toString();
    final accName = (refund['accountName'] ?? '').toString();
    final accNumber = (refund['accountNumber'] ?? '').toString();
    final reason = (refund['reason'] ?? 'Khách hủy đặt phòng').toString();
    final transferRef = (refund['providerRef'] ??
            refund['provider_ref'] ??
            refund['transferReference'] ??
            '')
        .toString();
    final isProcessing = _processingIds.contains(refundId);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceBase,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Refund #$refundId · Đơn #$bookingId',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary),
              ),
              _buildStatusBadge(status),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            MoneyFormatter.formatVnd(amount.round()),
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.primary),
          ),
          const SizedBox(height: 4),
          Text(
            'Lý do: $reason',
            style:
                const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceBase,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.textStrong,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    bankName.length > 6
                        ? bankName.substring(0, 6).toUpperCase()
                        : bankName.toUpperCase(),
                    style: const TextStyle(
                      color: AppColors.textInverse,
                      fontSize: 11,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        accName.isNotEmpty ? accName : 'Khách hàng',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary),
                      ),
                      Text(
                        accNumber.isNotEmpty ? 'STK: $accNumber' : bankName,
                        style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                            fontFamily: 'monospace'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (transferRef.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Mã chuyển khoản Napas: $transferRef',
              style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.successGreen,
                  fontWeight: FontWeight.w600),
            ),
          ],
          if (status == 'pending') ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: isProcessing ? null : () => _rejectRefund(refund),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textStrong,
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,
                      vertical: AppSpacing.s8,
                    ),
                    minimumSize: const Size(0, AppSpacing.touchMin),
                  ),
                  child: const Text('Từ chối'),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: isProcessing ? null : () => _approveRefund(refund),
                  icon: const Icon(LucideIcons.arrowUpRight, size: 14),
                  label: isProcessing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: AppColors.textInverse))
                      : const Text('Duyệt & Hoàn tiền'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.textInverse,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,
                      vertical: AppSpacing.s8,
                    ),
                    minimumSize: const Size(0, AppSpacing.touchMin),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    Color textColor;
    String label;
    IconData icon;

    switch (status) {
      case 'paid':
      case 'succeeded':
      case 'completed':
      case 'refunded':
        textColor = AppColors.successGreen;
        label = status == 'paid' ? 'Đã chi tiền' : 'Đã hoàn tiền';
        icon = LucideIcons.check;
        break;
      case 'rejected':
      case 'cancelled':
      case 'failed':
        textColor = AppColors.errorRed;
        label = status == 'failed' ? 'Thất bại' : 'Đã từ chối';
        icon = LucideIcons.x;
        break;
      case 'processing':
        textColor = AppColors.primary;
        label = 'Đang xử lý';
        icon = LucideIcons.refreshCw;
        break;
      case 'approved':
        textColor = AppColors.primary;
        label = 'Đã duyệt';
        icon = LucideIcons.clock;
        break;
      case 'pending':
      default:
        textColor = AppColors.warningAmber;
        label = 'Chờ duyệt';
        icon = LucideIcons.clock;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.surfaceBase,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: textColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w700, color: textColor),
          ),
        ],
      ),
    );
  }
}

// ── 7. TIN NHẮN HỖ TRỢ (/admin/tin-nhan) ──
class _AdminMessagesTab extends ConsumerStatefulWidget {
  const _AdminMessagesTab({this.initialConversationId});

  final String? initialConversationId;

  @override
  ConsumerState<_AdminMessagesTab> createState() => _AdminMessagesTabState();
}

class _AdminMessagesTabState extends ConsumerState<_AdminMessagesTab> {
  String? _selectedConversationId;

  @override
  void initState() {
    super.initState();
    _selectedConversationId = widget.initialConversationId;
  }

  @override
  void didUpdateWidget(covariant _AdminMessagesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialConversationId != oldWidget.initialConversationId &&
        widget.initialConversationId != null) {
      _selectedConversationId = widget.initialConversationId;
    }
  }

  Future<void> _openNewSupportChatSheet() async {
    final searchCtrl = TextEditingController();
    List<Map<String, dynamic>> users = const [];
    bool loading = true;
    String? errorMsg;

    Future<void> fetchUsers(
      void Function(void Function()) setModalState,
      String keyword,
    ) async {
      setModalState(() {
        loading = true;
        errorMsg = null;
      });
      try {
        final res =
            await ref.read(adminPortalViewModelProvider).getAdminUsersPaginated(
                  page: 1,
                  limit: 20,
                  search: keyword.trim(),
                );
        final actorId = ref.read(authNotifierProvider).valueOrNull?.id ?? '';
        final parsed = res.items
            .where((u) => '${u['userId'] ?? u['id'] ?? ''}'.trim() != actorId)
            .toList();
        setModalState(() {
          users = parsed;
          loading = false;
        });
      } catch (e) {
        setModalState(() {
          loading = false;
          errorMsg = AdminPortalViewModel.extractErrorMessage(
            e,
            'Không thể tải danh sách người dùng.',
          );
        });
      }
    }

    var initialized = false;
    final pickedUserId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AdminStudioTokens.groupSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (!initialized) {
              initialized = true;
              unawaited(fetchUsers(setModalState, ''));
            }
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 16,
                  bottom: MediaQuery.viewInsetsOf(ctx).bottom + 16,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Bắt đầu trò chuyện hỗ trợ',
                              style: AdminStudioTokens.sectionTitle,
                            ),
                          ),
                          AdminStudioCircleButton(
                            icon: LucideIcons.x,
                            tooltip: 'Đóng',
                            onTap: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: searchCtrl,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (v) => fetchUsers(setModalState, v),
                        decoration: InputDecoration(
                          hintText:
                              'Tìm tên, email hoặc SĐT Chủ nhà / Khách...',
                          prefixIcon: const Icon(LucideIcons.search, size: 18),
                          suffixIcon: IconButton(
                            tooltip: 'Tìm kiếm người dùng',
                            icon: const Icon(LucideIcons.arrowRight, size: 18),
                            onPressed: () =>
                                fetchUsers(setModalState, searchCtrl.text),
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: AdminStudioTokens.cardSurface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: const BorderSide(
                              color: AdminStudioTokens.hairline,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: const BorderSide(
                              color: AdminStudioTokens.hairline,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (loading)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AdminStudioTokens.obsidian,
                            ),
                          ),
                        )
                      else if (errorMsg != null)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            errorMsg!,
                            style: AdminStudioTokens.cardSubtitle,
                          ),
                        )
                      else if (users.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'Không tìm thấy người dùng phù hợp.',
                            style: AdminStudioTokens.cardSubtitle,
                          ),
                        )
                      else
                        Flexible(
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: users.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, idx) {
                              final u = users[idx];
                              final uid =
                                  '${u['userId'] ?? u['id'] ?? ''}'.trim();
                              final name =
                                  '${u['fullName'] ?? u['email'] ?? 'Người dùng #$uid'}'
                                      .trim();
                              final email = '${u['email'] ?? ''}'.trim();
                              final role = '${u['role'] ?? 'guest'}'
                                  .trim()
                                  .toUpperCase();
                              return InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => Navigator.of(ctx).pop(uid),
                                child: AdminStudioInnerCard(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      AdminStudioAvatar(
                                        name: name,
                                        imageUrl: _resolveAdminUserAvatarUrl(u),
                                        size: 38,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  AdminStudioTokens.cardTitle,
                                            ),
                                            if (email.isNotEmpty)
                                              Text(
                                                '$email · $role',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AdminStudioTokens
                                                    .cardSubtitle,
                                              ),
                                          ],
                                        ),
                                      ),
                                      const Icon(
                                        AppSemanticIcons.messageHost,
                                        size: 17,
                                        color: AdminStudioTokens.iconInk,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    searchCtrl.dispose();

    if (pickedUserId == null || pickedUserId.isEmpty || !mounted) return;
    try {
      final conv = await ref
          .read(adminPortalViewModelProvider)
          .openDirectSupportConversation(pickedUserId);
      if (!mounted) return;
      setState(() {
        _selectedConversationId = conv.id;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = AdminPortalViewModel.extractErrorMessage(
        e,
        'Không thể khởi tạo cuộc trò chuyện hỗ trợ.',
      );
      AppToast.show(context, msg, type: AppToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 1024;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    final chatView = MessagesScreen(
      isAdminPortal: true,
      initialConversationId: _selectedConversationId,
    );

    final toolbar = Container(
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 18 : 12,
        vertical: 8,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: AdminStudioTokens.hairline),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            AppSemanticIcons.messageHost,
            size: 17,
            color: AdminStudioTokens.iconInk,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Kênh hỗ trợ Chủ nhà & Khách hàng',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AdminStudioTokens.cardTitle.copyWith(fontSize: 13.5),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            key: const Key('admin_new_chat_button'),
            style: _kPillOutlinedStyle,
            onPressed: _openNewSupportChatSheet,
            icon: const Icon(
              LucideIcons.plus,
              size: 15,
              color: AdminStudioTokens.iconInk,
            ),
            label: const Text('Nhắn tin mới'),
          ),
        ],
      ),
    );

    if (isDesktop) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AdminStudioTokens.cardRadius),
            border: Border.all(color: AdminStudioTokens.groupBorder),
            boxShadow: AdminStudioTokens.cardShadow,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              toolbar,
              Expanded(child: chatView),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        if (!keyboardOpen) toolbar,
        Expanded(child: chatView),
      ],
    );
  }
}

// ── 10. NHẬT KÝ HỆ THỐNG (/admin/nhat-ky) ──
class _AdminLogsTab extends ConsumerStatefulWidget {
  const _AdminLogsTab({this.initialSearchQuery = ''});

  final String initialSearchQuery;

  @override
  ConsumerState<_AdminLogsTab> createState() => _AdminLogsTabState();
}

class _AdminLogsTabState extends ConsumerState<_AdminLogsTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _verticalScrollCtrl = ScrollController();
  Timer? _debounce;
  String _type = 'all';
  String _sort = 'desc';
  String _search = '';
  int _page = 1;
  final int _limit = 15;
  int _total = 0;
  int _totalPages = 1;
  int _allCount = 0;
  int _auditCount = 0;
  int _securityCount = 0;
  int _notificationCount = 0;
  List<Map<String, dynamic>> _logs = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialSearchQuery.trim().isNotEmpty) {
      _searchCtrl.text = widget.initialSearchQuery.trim();
      _search = widget.initialSearchQuery.trim();
    }
    _fetchLogs();
  }

  // Giải thuật đồng bộ từ khóa tìm kiếm toàn cục từ header Desktop xuống tab Nhật ký khi `initialSearchQuery` đổi.
  @override
  void didUpdateWidget(covariant _AdminLogsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextQuery = widget.initialSearchQuery.trim();
    if (oldWidget.initialSearchQuery.trim() != nextQuery &&
        nextQuery != _search) {
      _debounce?.cancel();
      _searchCtrl.text = nextQuery;
      setState(() {
        _search = nextQuery;
        _page = 1;
      });
      _fetchLogs();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _verticalScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchLogs() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result =
          await ref.read(adminPortalViewModelProvider).getAdminLogsPaginated(
                type: _type,
                search: _search,
                page: _page,
                limit: _limit,
                sort: _sort,
              );
      if (!mounted) return;
      setState(() {
        _logs = result.items;
        _page = result.page;
        _total = result.total;
        _totalPages = result.totalPages;
        _allCount = result.allCount;
        _auditCount = result.auditCount;
        _securityCount = result.securityCount;
        _notificationCount = result.notificationCount;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể tải nhật ký hệ thống.',
        );
        _loading = false;
      });
    }
  }

  String _formatDateTime(String? raw) {
    if (raw == null || raw.isEmpty) return '—';
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return raw;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year} ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  (String, Color) _logTypeBadge(String type) {
    switch (type.toLowerCase()) {
      case 'security':
        return ('Bảo mật', AdminStudioTokens.bentoRoseCta);
      case 'notification':
        return ('Thông báo', AdminStudioTokens.bentoSolidEmerald);
      case 'audit':
      default:
        return ('Audit', AdminStudioTokens.bentoSolidDark);
    }
  }

  Future<void> _showLogDetailDialog(Map<String, dynamic> row) async {
    final (badgeLabel, badgeColor) =
        _logTypeBadge('${row['logType'] ?? 'audit'}');
    final metadata = row['metadata'];
    final metadataStr = metadata is Map && metadata.isNotEmpty
        ? metadata.entries.map((e) => '${e.key}: ${e.value}').join('\n')
        : 'Không có metadata đính kèm.';

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: AppRadii.roundedModal,
        ),
        title: Row(
          children: [
            AdminSolidBadge(
              label: badgeLabel,
              backgroundColor: badgeColor,
              minWidth: 84,
            ),
            const SizedBox(width: AppSpacing.s12),
            Expanded(
              child: Text(
                '${row['action'] ?? 'Chi tiết nhật ký'}',
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Thời gian: ${_formatDateTime(row['createdAt']?.toString())}',
                  style:
                      const TextStyle(fontSize: 13, color: Color(0xFF4B5563)),
                ),
                const SizedBox(height: 6),
                Text(
                  'Người thực hiện: ${row['actorName'] ?? 'Hệ thống'}',
                  style:
                      const TextStyle(fontSize: 13, color: Color(0xFF4B5563)),
                ),
                const SizedBox(height: 6),
                Text(
                  'Đối tượng / IP: ${row['targetSummary'] ?? '—'}'
                  '${row['ipAddress'] != null ? ' · ${row['ipAddress']}' : ''}',
                  style:
                      const TextStyle(fontSize: 13, color: Color(0xFF4B5563)),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Chi tiết Payload / Metadata',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AdminStudioTokens.bentoSoftPanel,
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: AdminStudioTokens.bentoCardBorder),
                  ),
                  child: SelectableText(
                    metadataStr,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: AdminStudioTokens.bentoSolidDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AdminStudioTokens.bentoSolidDark,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final horizontalPad = width >= 1360 ? 36.0 : (width >= 1024 ? 20.0 : 16.0);
    final filters = [
      ('all', 'Tất cả ($_allCount)'),
      ('audit', 'Quản trị (Audit)${_auditCount > 0 ? ' ($_auditCount)' : ''}'),
      (
        'security',
        'Bảo mật (Security)${_securityCount > 0 ? ' ($_securityCount)' : ''}',
      ),
      (
        'notification',
        'Thông báo${_notificationCount > 0 ? ' ($_notificationCount)' : ''}',
      ),
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPad, 6, horizontalPad, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Nhật ký hệ thống',
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: AdminStudioTokens.bentoSolidDark,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AdminStudioTokens.bentoCardBorder),
                ),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: filters.map((f) {
                    final (id, label) = f;
                    final selected = _type == id;
                    return InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        setState(() {
                          _type = id;
                          _page = 1;
                        });
                        _fetchLogs();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? AdminStudioTokens.bentoSolidDark
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: selected
                                ? Colors.white
                                : AdminStudioTokens.bentoNavInk,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: AdminBentoCard(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (width < 1024) ...[
                    TextField(
                      controller: _searchCtrl,
                      onChanged: (v) {
                        _debounce?.cancel();
                        _debounce =
                            Timer(const Duration(milliseconds: 350), () {
                          if (!mounted) return;
                          setState(() {
                            _search = v.trim();
                            _page = 1;
                          });
                          _fetchLogs();
                        });
                      },
                      decoration: InputDecoration(
                        hintText: 'Tìm người thực hiện, hành động, IP...',
                        prefixIcon: const Icon(LucideIcons.search, size: 16),
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_loading)
                    const Expanded(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null)
                    Expanded(
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              style: const TextStyle(
                                color: AdminStudioTokens.bentoRoseCta,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: _fetchLogs,
                              child: const Text('Thử lại'),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (_logs.isEmpty)
                    const Expanded(
                      child: Center(
                        child: Text(
                          'Chưa có bản ghi nhật ký phù hợp.',
                          style: TextStyle(color: Color(0xFF6B7684)),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, tableConstraints) {
                          final tableWidth = math.max(
                            760.0,
                            tableConstraints.maxWidth,
                          );
                          const headerStyle = TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF6B7684),
                          );
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: tableWidth,
                              height: tableConstraints.maxHeight,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      8,
                                      4,
                                      16,
                                      10,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 17,
                                          child: InkWell(
                                            onTap: () {
                                              setState(() {
                                                _sort = _sort == 'desc'
                                                    ? 'asc'
                                                    : 'desc';
                                                _page = 1;
                                              });
                                              _fetchLogs();
                                            },
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Text(
                                                  'Thời gian',
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: AdminStudioTokens
                                                        .bentoSolidDark,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  _sort == 'desc' ? '↓' : '↑',
                                                  style: const TextStyle(
                                                    fontSize: 12.5,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const Expanded(
                                          flex: 13,
                                          child: Text(
                                            'Loại log',
                                            style: headerStyle,
                                          ),
                                        ),
                                        const Expanded(
                                          flex: 20,
                                          child: Text(
                                            'Người thực hiện',
                                            style: headerStyle,
                                          ),
                                        ),
                                        const Expanded(
                                          flex: 22,
                                          child: Text(
                                            'Hành động',
                                            style: headerStyle,
                                          ),
                                        ),
                                        const Expanded(
                                          flex: 18,
                                          child: Text(
                                            'Đối tượng / IP',
                                            style: headerStyle,
                                          ),
                                        ),
                                        const SizedBox(
                                          width: 96,
                                          child: Align(
                                            alignment: Alignment.centerRight,
                                            child: Text(
                                              'Chi tiết',
                                              style: headerStyle,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Divider(
                                    height: 1,
                                    thickness: 0.7,
                                    color: AdminStudioTokens.hairline,
                                  ),
                                  Expanded(
                                    child: Scrollbar(
                                      controller: _verticalScrollCtrl,
                                      thumbVisibility: true,
                                      interactive: true,
                                      radius: const Radius.circular(999),
                                      child: ListView.separated(
                                        controller: _verticalScrollCtrl,
                                        primary: false,
                                        padding: const EdgeInsets.only(
                                          right: 12,
                                        ),
                                        itemCount: _logs.length,
                                        separatorBuilder: (_, __) =>
                                            const Divider(
                                          height: 1,
                                          thickness: 0.6,
                                          color: AdminStudioTokens.hairline,
                                        ),
                                        itemBuilder: (context, index) {
                                          final row = _logs[index];
                                          final (badgeLabel, badgeColor) =
                                              _logTypeBadge(
                                            '${row['logType'] ?? 'audit'}',
                                          );
                                          final targetIp = [
                                            if ((row['targetSummary'] ?? '')
                                                .toString()
                                                .isNotEmpty)
                                              '${row['targetSummary']}',
                                            if ((row['ipAddress'] ?? '')
                                                .toString()
                                                .isNotEmpty)
                                              '${row['ipAddress']}',
                                          ].join(' · ');

                                          return Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 11,
                                            ),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  flex: 17,
                                                  child: Text(
                                                    _formatDateTime(
                                                      row['createdAt']
                                                          ?.toString(),
                                                    ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 12.5,
                                                      color: Color(0xFF4B5563),
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  flex: 13,
                                                  child: Align(
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    child: AdminSolidBadge(
                                                      label: badgeLabel,
                                                      backgroundColor:
                                                          badgeColor,
                                                      minWidth: 96,
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  flex: 20,
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                      right: 10,
                                                    ),
                                                    child: Text(
                                                      '${row['actorName'] ?? 'Hệ thống'}',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: AdminStudioTokens
                                                            .bentoSolidDark,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  flex: 22,
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                      right: 10,
                                                    ),
                                                    child: Text(
                                                      '${row['action'] ?? '—'}',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        color: AdminStudioTokens
                                                            .bentoSolidDark,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  flex: 18,
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                      right: 10,
                                                    ),
                                                    child: Text(
                                                      targetIp.isNotEmpty
                                                          ? targetIp
                                                          : '—',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 12.5,
                                                        color:
                                                            Color(0xFF6B7684),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                SizedBox(
                                                  width: 96,
                                                  child: Align(
                                                    alignment:
                                                        Alignment.centerRight,
                                                    child: OutlinedButton(
                                                      style:
                                                          _kCompactPillOutlinedStyle,
                                                      onPressed: () =>
                                                          _showLogDetailDialog(
                                                        row,
                                                      ),
                                                      child: const Text(
                                                        'Xem log',
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Hiển thị ${_logs.length} trên $_total bản ghi · Nguồn: audit_logs, security_logs, notification_logs',
                style: const TextStyle(fontSize: 12, color: Color(0xFF6B7684)),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: _page > 1
                        ? () {
                            setState(() => _page -= 1);
                            _fetchLogs();
                          }
                        : null,
                    icon: const Icon(LucideIcons.chevronLeft, size: 16),
                  ),
                  Text(
                    'Trang $_page / $_totalPages',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  IconButton(
                    onPressed: _page < _totalPages
                        ? () {
                            setState(() => _page += 1);
                            _fetchLogs();
                          }
                        : null,
                    icon: const Icon(LucideIcons.chevronRight, size: 16),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
