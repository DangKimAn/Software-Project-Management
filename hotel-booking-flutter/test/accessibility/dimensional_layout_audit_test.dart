import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotel_booking_flutter/app/theme/app_radii.dart';
import 'package:hotel_booking_flutter/app/theme/app_spacing.dart';
import 'package:hotel_booking_flutter/app/theme/app_theme.dart';
import 'package:hotel_booking_flutter/app/theme/app_typography.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/theme/admin_studio_tokens.dart';
import 'package:hotel_booking_flutter/features/host/presentation/widgets/host_chat_composer_bar.dart';
import 'package:hotel_booking_flutter/features/host/presentation/widgets/host_studio_widgets.dart';
import 'package:hotel_booking_flutter/shared/theme/studio_tokens_base.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_dialog.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_error_view.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  group('Dimensional Drawing Invariants (agent/dimensional-drawing)', () {
    test(
      'DD-02: Concentric corner radius formula R2 = max(min, R1 - B - S6) holds across core and Studio tokens',
      () {
        expect(
          AppRadii.concentricInner(
            outer: AppRadii.card,
            border: 1.0,
            inset: AppSpacing.s12,
          ),
          AppRadii.cardInner,
        );
        expect(
          AppRadii.concentricInner(
            outer: AppRadii.modal,
            border: 1.0,
            inset: AppSpacing.s12,
          ),
          AppRadii.modalInner,
        );
        expect(
          AdminStudioTokens.cardRadius,
          AppRadii.concentricInner(
            outer: AdminStudioTokens.groupRadius,
            border: StudioTokensBase.groupBorderWidth,
            inset: StudioTokensBase.groupInset,
          ),
        );
        expect(
          HostStudioTokens.cardRadius,
          AppRadii.concentricInner(
            outer: HostStudioTokens.groupRadius,
            border: StudioTokensBase.groupBorderWidth,
            inset: StudioTokensBase.groupInset,
          ),
        );
        expect(
          AdminStudioTokens.bentoInnerRadius,
          AppRadii.concentricInner(
            outer: AdminStudioTokens.bentoCardRadius,
            border: 1.0,
            inset: AppSpacing.s12,
          ),
        );
      },
    );

    test(
      'DD-03: All core and Studio typography tokens define explicit line-height >= 1.20 and integer fontSize',
      () {
        final styles = <String, TextStyle>{
          'AppTypography.displayLarge': AppTypography.displayLarge,
          'AppTypography.displayMedium': AppTypography.displayMedium,
          'AppTypography.sectionHeading': AppTypography.sectionHeading,
          'AppTypography.titleLarge': AppTypography.titleLarge,
          'AppTypography.cardTitle': AppTypography.cardTitle,
          'AppTypography.titleSmall': AppTypography.titleSmall,
          'AppTypography.bodyLarge': AppTypography.bodyLarge,
          'AppTypography.bodyMedium': AppTypography.bodyMedium,
          'AppTypography.bodyMuted': AppTypography.bodyMuted,
          'AppTypography.buttonText': AppTypography.buttonText,
          'AppTypography.labelMedium': AppTypography.labelMedium,
          'AppTypography.labelSmall': AppTypography.labelSmall,
          'AppTypography.caption': AppTypography.caption,
          'AppTypography.priceHighlight': AppTypography.priceHighlight,
          'AdminStudioTokens.headerEyebrow': AdminStudioTokens.headerEyebrow,
          'AdminStudioTokens.headerGreeting': AdminStudioTokens.headerGreeting,
          'AdminStudioTokens.sectionTitle': AdminStudioTokens.sectionTitle,
          'AdminStudioTokens.kpiValue': AdminStudioTokens.kpiValue,
          'AdminStudioTokens.kpiLabel': AdminStudioTokens.kpiLabel,
          'AdminStudioTokens.cardTitle': AdminStudioTokens.cardTitle,
          'AdminStudioTokens.cardSubtitle': AdminStudioTokens.cardSubtitle,
          'AdminStudioTokens.bodyRegular': AdminStudioTokens.bodyRegular,
          'AdminStudioTokens.metaCaption': AdminStudioTokens.metaCaption,
          'AdminStudioTokens.pillText': AdminStudioTokens.pillText,
          'HostStudioTokens.headerEyebrow': HostStudioTokens.headerEyebrow,
          'HostStudioTokens.headerTitle': HostStudioTokens.headerTitle,
          'HostStudioTokens.sectionTitle': HostStudioTokens.sectionTitle,
          'HostStudioTokens.kpiValue': HostStudioTokens.kpiValue,
          'HostStudioTokens.kpiLabel': HostStudioTokens.kpiLabel,
          'HostStudioTokens.cardTitle': HostStudioTokens.cardTitle,
          'HostStudioTokens.bodyRegular': HostStudioTokens.bodyRegular,
          'HostStudioTokens.metaCaption': HostStudioTokens.metaCaption,
          'HostStudioTokens.priceEmphasis': HostStudioTokens.priceEmphasis,
          'HostStudioTokens.pillText': HostStudioTokens.pillText,
        };

        for (final entry in styles.entries) {
          final style = entry.value;
          expect(
            style.height,
            isNotNull,
            reason: '${entry.key} must specify explicit line-height',
          );
          expect(
            style.height!,
            greaterThanOrEqualTo(1.20),
            reason:
                '${entry.key} height (${style.height}) must be >= 1.20 for Vietnamese/Korean legibility',
          );
          expect(
            style.fontSize,
            isNotNull,
            reason: '${entry.key} must specify fontSize',
          );
          expect(
            style.fontSize! % 1,
            0.0,
            reason:
                '${entry.key} fontSize (${style.fontSize}) must be an integer token',
          );
          expect(
            style.fontSize!,
            greaterThanOrEqualTo(11.0),
            reason: '${entry.key} fontSize (${style.fontSize}) must be >= 11dp',
          );
        }
      },
    );

    test(
      'DD-06: Shadow envelope E1/E2/E3 derivation matches dimensional-drawing equations',
      () {
        final env = AppSpacing.shadowEnvelope(
          blurRadius: 24,
          spreadRadius: 0,
          offsetY: 8,
        );
        expect(env.top, 16.0);
        expect(env.side, 24.0);
        expect(env.bottom, 32.0);

        final spreadEnv = AppSpacing.shadowEnvelope(
          blurRadius: 72,
          spreadRadius: -16,
          offsetY: 32,
        );
        expect(spreadEnv.top, 24.0);
        expect(spreadEnv.side, 56.0);
        expect(spreadEnv.bottom, 88.0);
      },
    );

    testWidgets(
      'DD-04 & DD-05: AppDialog.showActionSheet has >= 48dp close target, no double SafeArea gap, and zero overflow at 320dp x 2.0x textScale',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                size: const Size(320, 640),
                padding: const EdgeInsets.only(top: 47, bottom: 34),
                viewPadding: const EdgeInsets.only(top: 47, bottom: 34),
                textScaler: const TextScaler.linear(2.0),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: ElevatedButton(
                    onPressed: () {
                      AppDialog.showActionSheet(
                        context,
                        title: 'Xác nhận đăng xuất tài khoản',
                        message: List.filled(
                          8,
                          'Bạn sẽ cần đăng nhập lại để quản lý đặt phòng và tin nhắn.',
                        ).join(' '),
                        confirmText: 'Đăng xuất ngay',
                        cancelText: 'Ở lại trang',
                        icon: const Icon(LucideIcons.logOut, size: 18),
                        isDestructive: true,
                      );
                    },
                    child: const Text('Mở sheet'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Mở sheet'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        // Close button must satisfy >= 48x48dp touch target
        final closeBtnFinder = find.byTooltip('Đóng');
        expect(closeBtnFinder, findsOneWidget);
        final closeSize = tester.getSize(closeBtnFinder);
        expect(closeSize.width, greaterThanOrEqualTo(48.0));
        expect(closeSize.height, greaterThanOrEqualTo(48.0));

        // Cancel button bottom must NOT suffer from double bottom SafeArea padding (34 + 34 + 20 = 88)
        final cancelBtnRect =
            tester.getRect(find.byKey(const Key('logout_cancel_btn')));
        final gapFromScreenBottom = 640.0 - cancelBtnRect.bottom;
        expect(
          gapFromScreenBottom,
          lessThan(70.0),
          reason:
              'Bottom gap ($gapFromScreenBottom) indicates double SafeArea padding',
        );
      },
    );

    testWidgets(
      'DD-05: AppModal right-aligns footer actions and bounds modal height on small viewport',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 700);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: AppModal(
                title: 'Kiểm tra bố cục hộp thoại',
                subtitle: 'Footer căn lề cuối theo chuẩn dimensional-drawing',
                onClose: () {},
                actions: [
                  OutlinedButton(
                    key: const Key('modal_secondary_btn'),
                    onPressed: () {},
                    child: const Text('Hủy'),
                  ),
                  FilledButton(
                    key: const Key('modal_primary_btn'),
                    onPressed: () {},
                    child: const Text('Xác nhận'),
                  ),
                ],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: List.generate(
                    12,
                    (i) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text('Nội dung dòng số ${i + 1}'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final dialogRect = tester.getRect(find.byType(Dialog));
        final primaryRect =
            tester.getRect(find.byKey(const Key('modal_primary_btn')));
        final secondaryRect =
            tester.getRect(find.byKey(const Key('modal_secondary_btn')));

        // Primary button sits to the right of secondary and close to dialog's right edge
        expect(primaryRect.left, greaterThan(secondaryRect.left));
        expect(
          dialogRect.right - primaryRect.right,
          lessThanOrEqualTo(48.0),
          reason: 'Footer actions should be end-aligned near right padding',
        );
      },
    );

    testWidgets(
      'DD-04 & DD-05: HostChatComposerBar keeps all 6 controls >= 44x44dp without overflow at 320dp x 1.6x textScale',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final ctrl = TextEditingController();
        final focus = FocusNode();
        addTearDown(() {
          ctrl.dispose();
          focus.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                size: const Size(320, 640),
                textScaler: const TextScaler.linear(1.6),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: HostChatComposerBar(
                  controller: ctrl,
                  focusNode: focus,
                  isRecordingVoice: false,
                  sendingMessage: false,
                  onShowMoreOptions: () {},
                  onOpenCamera: () {},
                  onPickGalleryImage: () {},
                  onToggleVoiceRecording: () {},
                  onShowEmojiSelector: () {},
                  onSendQuickEmoji: () {},
                  onChooseQuickEmoji: () {},
                  onSendMessage: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final keyName in const [
          'chat_more_features_btn',
          'chat_camera_btn',
          'chat_gallery_btn',
          'chat_mic_btn',
          'chat_input_smile_btn',
          'chat_quick_emoji_btn',
        ]) {
          final finder = find.byKey(Key(keyName));
          expect(finder, findsOneWidget, reason: '$keyName must stay present');
          final size = tester.getSize(finder);
          expect(
            size.width,
            greaterThanOrEqualTo(AppSpacing.touchMin),
            reason: '$keyName width (${size.width}) must be >= 44dp',
          );
          expect(
            size.height,
            greaterThanOrEqualTo(AppSpacing.touchMin),
            reason: '$keyName height (${size.height}) must be >= 44dp',
          );
        }
      },
    );

    testWidgets(
      'DD-06: AppErrorView provides shadow envelope padding >= E2 (24dp) sides and E3 (32dp) bottom',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: AppErrorView(
                message: 'Không thể kết nối máy chủ.',
                onRetry: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final env = AppSpacing.shadowEnvelope(blurRadius: 24, offsetY: 8);
        final paddings = tester.widgetList<Padding>(find.descendant(
          of: find.byType(AppErrorView),
          matching: find.byType(Padding),
        ));
        final hasSafeEnvelopePadding = paddings.any((p) {
          final resolved = p.padding.resolve(TextDirection.ltr);
          return resolved.left >= env.side &&
              resolved.right >= env.side &&
              resolved.bottom >= env.bottom;
        });
        expect(hasSafeEnvelopePadding, isTrue);
      },
    );
  });
}
