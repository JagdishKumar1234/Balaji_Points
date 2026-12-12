// App Store screenshots: drives the real app on an iOS simulator through the
// screens for the store listing. It prints `APPSTORE_SHOT:<name>` and holds
// the screen still; tool/appstore_screenshots.sh watches for that line and
// saves the simulator screen (with the real iOS status bar).
//
// Runs only against the local Firebase emulators, seeded by
// functions/scripts/appstore_screenshot_seed.js (fictional members).
// Not part of `flutter test`. See docs/ios_app_store_release_plan.md, section 6.
import 'package:balaji_points/config/routes.dart';
import 'package:balaji_points/core/firebase/test_emulators.dart';
import 'package:balaji_points/main.dart' as app;
import 'package:balaji_points/providers/auth_provider.dart';
import 'package:balaji_points/services/platform/onboarding_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

const _memberPhone = '9000000101';
const _memberPin = '1234';
const _adminEmail = 'eroad.admin@demo.local';
const _adminPassword = 'Demo@12345';
// Kan-B Avatar Series (2 MB): small, so each run fetches little live data.
const _viewerCatalog = '/catalogs/doors/DK51atX1ryCcp9N8jZw7/view';

/// Seconds the screen is held still after each marker, for the capture.
const _hold = Duration(seconds: 5);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Real frames all the time, so animations and network images finish.
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('App Store screenshots', (tester) async {
    if (!TestEmulators.enabled || !TestEmulators.screenshots) {
      fail(
        'Run with --dart-define=USE_FIREBASE_EMULATORS=true '
        '--dart-define=SCREENSHOTS=true',
      );
    }
    await OnboardingPrefs.setCompleted();
    app.main();
    await _wait(tester, 8);

    // Looked up fresh each time: the app's context changes as it runs.
    AuthNotifier auth() => ProviderScope.containerOf(
      navigatorKey.currentContext!,
      listen: false,
    ).read(authProvider.notifier);
    GoRouter router() => GoRouter.of(navigatorKey.currentContext!);
    Future<void> go(String path, {int seconds = 4}) async {
      router().go(path);
      await _wait(tester, seconds);
    }

    // Start signed out, whatever an earlier run left behind.
    await auth().logout();
    await go('/login', seconds: 3);

    // ── Guest (no login) ──
    await go('/guest', seconds: 5);
    await _shot(tester, 'guest_home');
    await go('/branches', seconds: 5);
    await _shot(tester, 'branches');

    // ── Member ──
    await go('/login', seconds: 2);
    await auth().loginWithPin(phoneNumber: _memberPhone, pin: _memberPin);
    await _wait(tester, 4);
    await go('/', seconds: 12);
    await _shot(tester, 'home');
    await _scrollDown(tester, 0.75);
    await _shot(tester, 'home_leaderboard');

    await go('/catalogs', seconds: 10);
    await _shot(tester, 'catalogs');
    await go('/catalogs/doors', seconds: 8);
    await _shot(tester, 'catalogs_doors');
    await go(_viewerCatalog, seconds: 20);
    await _shot(tester, 'catalog_viewer');

    await go('/wallet', seconds: 8);
    await _shot(tester, 'wallet');
    await go('/add-bill', seconds: 5);
    await _shot(tester, 'add_bill');
    await go('/notifications', seconds: 6);
    await _shot(tester, 'notifications');
    await go('/profile', seconds: 6);
    await _shot(tester, 'profile');

    // ── Branch admin: member search ──
    await auth().logout();
    await go('/login', seconds: 3);
    await auth().loginWithEmailAndPassword(
      email: _adminEmail,
      password: _adminPassword,
    );
    await _wait(tester, 4);
    await go('/admin', seconds: 10);
    await _shot(tester, 'admin_dashboard');
    final members = find.text('Members');
    if (members.evaluate().isNotEmpty) {
      await tester.tap(members.last);
      await _wait(tester, 6);
      final search = find.byWidgetPredicate(
        (w) =>
            w is TextField && w.decoration?.hintText == 'Search name or phone',
      );
      if (search.evaluate().isNotEmpty) {
        await tester.enterText(search.first, 'Kumar');
        FocusManager.instance.primaryFocus?.unfocus();
        await _wait(tester, 4);
        await _shot(tester, 'admin_member_search');
      }
    }

    // ignore: avoid_print
    print('APPSTORE_SHOT_DONE');
  });
}

/// Lets the app run in real time for [seconds], drawing frames.
Future<void> _wait(WidgetTester tester, int seconds) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  // ignore: avoid_print
  print('APPSTORE_SHOT:$name');
  final end = DateTime.now().add(_hold);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Scrolls the main vertical list down by [fraction] of the screen height.
Future<void> _scrollDown(WidgetTester tester, double fraction) async {
  final list = find.byWidgetPredicate(
    (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
  );
  if (list.evaluate().isEmpty) return;
  final height = tester.view.physicalSize.height / tester.view.devicePixelRatio;
  await tester.drag(list.first, Offset(0, -height * fraction));
  await _wait(tester, 3);
}
