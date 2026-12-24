// Test DB, read-only tour: opens every screen of the app as the Test DB
// branch admin, as members of each kind and as a guest, saving a screenshot
// and the visible text of each. Taps only navigation, never a button that
// changes data.
//
//   tool/testdb_ui.sh integration_test/testdb_explore_test.dart build/testdb/explore
//
// Runs against the LIVE project (needs --dart-define=TESTDB_LIVE=true).
// Not part of `flutter test`.
import 'package:balaji_points/config/routes.dart';
import 'package:balaji_points/main.dart' as app;
import 'package:balaji_points/services/platform/onboarding_prefs.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'testdb/testdb_ui.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Test DB: tour of every screen', (tester) async {
    if (!testDbLive) fail('Run with --dart-define=TESTDB_LIVE=true');
    tester.testTextInput.register();
    final u = TestDbUi(tester);
    noNotificationPrompts();

    app.main();
    for (var i = 0; i < 120 && navigatorKey.currentContext == null; i++) {
      await u.wait(0.5);
    }
    await u.wait(5);
    u.catchUiErrors();

    u.step('launch');
    await u.shot('launch');
    if (u.path == '/onboarding') {
      u.dumpTexts('onboarding');
      await OnboardingPrefs.setCompleted();
    }
    await u.logout();
    await u.shot('login');
    u.dumpTexts('login');

    // ── Guest ──
    u.step('guest');
    await u.go('/guest', seconds: 4);
    await u.shot('guest_home');
    u.dumpTexts('guest_home');
    for (final tab in ['Catalogs', 'Branches', 'Careers', 'Contact']) {
      final f = find.text(tab);
      if (await u.tap(f, seconds: 4, last: true)) {
        await u.shot('guest_${tab.toLowerCase()}');
        u.dumpTexts('guest_$tab');
      }
    }

    // ── Branch admin ──
    u.step('admin_login');
    await u.emailLogin(testDbAdminEmail, testDbAdminPassword);
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final me = uid == null
        ? null
        : (await FirebaseFirestore.instance.doc('users/$uid').get()).data();
    u.check('admin lands on /admin', u.path == '/admin', u.path);
    u.check(
      'signed-in admin belongs to Test DB',
      me?['branchId'] == testDbBranchId,
      '${me?['branchId']}',
    );
    if (me?['branchId'] != testDbBranchId) {
      u.summary();
      fail('Not the Test DB admin: stopping.');
    }
    await u.shot('admin_dashboard');
    u.dumpTexts('admin_dashboard');
    await u.drag(-0.5);
    await u.shot('admin_dashboard_2');
    u.dumpTexts('admin_dashboard_2');
    await u.drag(-0.5);
    await u.shot('admin_dashboard_3');
    u.dumpTexts('admin_dashboard_3');

    for (final label in [
      'Pending Bills',
      'Bill History',
      'Users',
      'Account requests',
      'Spin',
      'Notifications',
      'Offers',
      'Send Notification',
      'Send Greeting',
      'Catalogs',
      'Enquiries',
      'Report issues',
    ]) {
      u.step('admin_${label.toLowerCase().replaceAll(' ', '_')}');
      await u.go('/admin/spin-history', seconds: 1);
      await u.go('/admin', seconds: 3);
      final tile = find.text(label);
      if (!await u.scrollTo(tile)) {
        u.check('dashboard tile "$label"', false, 'not found');
        continue;
      }
      await u.tap(tile, seconds: 5);
      u.check('"$label" opens without an error', !u.showsError());
      final name = label.toLowerCase().replaceAll(' ', '_');
      await u.shot('admin_$name');
      u.dumpTexts('admin_$name');
      await u.drag(-0.5);
      await u.shot('admin_${name}_2');
      u.dumpTexts('admin_${name}_2');
    }

    for (final (name, route) in [
      ('admin_add_bill', '/admin/add-bill'),
      ('admin_spin_history', '/admin/spin-history'),
      ('admin_member_profile', '/admin/carpenter-profile/9000200001'),
      ('admin_account_requests_route', '/account-requests'),
    ]) {
      u.step(name);
      await u.go('/admin', seconds: 1);
      await u.push(route, seconds: 5);
      u.check('$route opens without an error', !u.showsError(), u.path);
      await u.shot(name);
      u.dumpTexts(name);
      await u.drag(-0.5);
      await u.shot('${name}_2');
      u.dumpTexts('${name}_2');
    }
    await u.logout();

    // ── Members ──
    for (final (who, phone) in [
      ('platinum_carpenter', '9000200001'),
      ('architect', '9000200031'),
      ('pending', '9000200052'),
      ('rejected', '9000200054'),
    ]) {
      u.step('member_$who');
      await u.pinLogin(phone, testDbMemberPin);
      await u.shot('member_${who}_after_login');
      u.dumpTexts('member_${who}_after_login');
      u.check('$who: path after login', true, u.path);
      if (u.path != '/') {
        await u.logout();
        continue;
      }
      await u.drag(-0.5);
      await u.shot('member_${who}_home_2');
      u.dumpTexts('member_${who}_home_2');
      await u.drag(-0.5);
      await u.shot('member_${who}_home_3');
      u.dumpTexts('member_${who}_home_3');
      if (who != 'platinum_carpenter') {
        await u.logout();
        continue;
      }
      for (final route in [
        '/wallet',
        '/notifications',
        '/profile',
        '/add-bill',
        '/catalogs',
        '/my-branch',
        '/about-us',
        '/report-issue',
        '/contact-us',
        '/edit-profile',
      ]) {
        final name = 'member${route.replaceAll('/', '_').replaceAll('-', '_')}';
        u.step(name);
        await u.go('/', seconds: 1);
        await u.push(route, seconds: 5);
        u.check('$route opens without an error', !u.showsError(), u.path);
        await u.shot(name);
        u.dumpTexts(name);
        await u.drag(-0.5);
        await u.shot('${name}_2');
        u.dumpTexts('${name}_2');
      }
      await u.logout();
    }

    u.summary();
  });
}
