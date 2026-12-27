import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/widgets/admin_studio_widgets.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_image.dart';

void main() {
  group('AdminStudioAvatar', () {
    testWidgets('renders initials badge when imageUrl is empty',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AdminStudioAvatar(
              name: 'Trần Ngọc Lan',
              imageUrl: '',
            ),
          ),
        ),
      );

      expect(find.text('TL'), findsOneWidget);
      expect(find.byType(AppImage), findsNothing);
    });

    testWidgets('wires initials errorWidget fallback when imageUrl is provided',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AdminStudioAvatar(
              name: 'Đặng Kim An',
              imageUrl: 'https://invalid.example.test/avatar.jpg',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final appImage = tester.widget<AppImage>(find.byType(AppImage));
      expect(appImage.errorWidget, isNotNull);
      expect(appImage.fit, equals(BoxFit.cover));
    });
  });
}
