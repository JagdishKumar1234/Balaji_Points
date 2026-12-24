import 'package:balaji_points/core/models/greeting_model.dart';
import 'package:balaji_points/core/notifications/notification_category.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/widgets/home_greeting_banner.dart';
import 'package:balaji_points/presentation/screens/carpenter/notifications/widgets/notification_tile.dart';
import 'package:balaji_points/presentation/widgets/shared/full_screen_image_viewer.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A branch admin's announcement shows for 24 hours; its photo opens full
/// screen; notification cards carry the app logo and a proper category.
void main() {
  Widget app(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  final posted = DateTime(2026, 12, 24, 10);

  group('24-hour announcements', () {
    test('shown until 24 hours after posting, then hidden', () {
      final data = {
        'active': true,
        'createdAt': Timestamp.fromDate(posted),
        'expiresAt': Timestamp.fromDate(posted.add(GreetingItem.validFor)),
      };
      final almost = posted.add(const Duration(hours: 23, minutes: 59));
      expect(GreetingItem.isLive(data, now: almost), isTrue);
      expect(
        GreetingItem.isLive(data, now: posted.add(GreetingItem.validFor)),
        isFalse,
      );
    });

    test('an older record with no expiry ends 24 hours after posting', () {
      final data = {
        'active': true,
        'createdAt': Timestamp.fromDate(posted),
        'expiresAt': null,
      };
      expect(
        GreetingItem.isLive(data, now: posted.add(const Duration(hours: 5))),
        isTrue,
      );
      expect(
        GreetingItem.isLive(data, now: posted.add(const Duration(days: 2))),
        isFalse,
      );
    });

    test('a switched-off announcement is never shown', () {
      final data = {
        'active': false,
        'createdAt': Timestamp.fromDate(posted),
        'expiresAt': Timestamp.fromDate(posted.add(GreetingItem.validFor)),
      };
      expect(GreetingItem.isLive(data, now: posted), isFalse);
      expect(GreetingItem.isLive(null, now: posted), isFalse);
    });
  });

  group('categories', () {
    test('announcements are listed as Announcement, not festival', () {
      expect(
        NotificationCategory.of({'type': 'greeting'}),
        NotificationCategory.general,
      );
      expect(
        NotificationCategory.of({'type': 'festivalGreeting'}),
        NotificationCategory.festival,
      );
    });

    test('spin winner and result notices are Spin Result', () {
      for (final type in ['spinWinner', 'spinResult', 'dailySpinWon']) {
        expect(
          NotificationCategory.of({'type': type}),
          NotificationCategory.dailySpin,
          reason: type,
        );
      }
    });
  });

  testWidgets('home banner photo opens full screen on tap', (tester) async {
    await tester.pumpWidget(
      app(
        HomeGreetingBanner(
          greeting: GreetingItem(
            id: 'g1',
            message: 'Shop closed on Sunday',
            createdAt: posted,
            createdBy: 'admin',
            active: true,
            imageUrl: 'https://example.test/photo.jpg',
          ),
          onDismiss: () {},
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('greeting-photo')));
    await tester.pumpAndSettle();

    expect(find.byType(FullScreenImageViewer), findsOneWidget);
  });

  testWidgets('notification card shows the app logo and opens its photo', (
    tester,
  ) async {
    var opened = 0;
    await tester.pumpWidget(
      app(
        NotificationTile(
          category: NotificationCategory.general,
          type: 'greeting',
          title: 'New Announcement',
          body: 'Shop closed on Sunday',
          time: '10:00 AM',
          imageUrl: 'https://example.test/photo.jpg',
          onTap: () => opened++,
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('notification-app-logo')), findsOneWidget);
    expect(find.text('Announcement'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('notification-photo')));
    await tester.pumpAndSettle();

    expect(find.byType(FullScreenImageViewer), findsOneWidget);
    // The photo tap opens the photo, not the notification's screen.
    expect(opened, 0);
  });

  testWidgets('a card with no photo shows none', (tester) async {
    await tester.pumpWidget(
      app(
        NotificationTile(
          category: NotificationCategory.bill,
          type: 'billApproved',
          title: 'Bill approved',
          body: '12 points added',
          time: '10:00 AM',
          onTap: () {},
        ),
      ),
    );
    expect(find.byKey(const ValueKey('notification-app-logo')), findsOneWidget);
    expect(find.byKey(const ValueKey('notification-photo')), findsNothing);
  });
}
