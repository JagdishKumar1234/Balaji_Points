// Test DB, iOS push: signs in as a Test DB member and as the branch admin,
// logs this phone's push identity (APNs and FCM tokens) at each sign-in,
// asks the runner to send two real pushes to the saved token (direct FCM,
// and the app's notification queue) and checks both reach the app. Then
// checks that logging out removes the token from the user's record.
//
//   tool/testdb_ui.sh integration_test/testdb_push_test.dart build/testdb/push "iPhone 16 Pro"
//
// The runner sees TESTDB_PUSH:<userId> and runs functions/scripts/testdb_push.js.
// Needs --dart-define=TESTDB_LIVE=true. Not part of `flutter test`.
import 'package:balaji_points/config/routes.dart';
import 'package:balaji_points/main.dart' as app;
import 'package:balaji_points/services/platform/onboarding_prefs.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'testdb/testdb_ui.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Test DB: iOS push reaches the app', (tester) async {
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
    if (u.path == '/onboarding') await OnboardingPrefs.setCompleted();
    await u.logout();

    final received = <RemoteMessage>[];
    final sub = FirebaseMessaging.onMessage.listen((m) {
      received.add(m);
      u.log(
        'TESTDB_PUSHGOT:${m.data['testdb'] ?? ''}:${m.notification?.title ?? ''}',
      );
    });

    /// Asks the runner for two pushes to [userId] and waits for them.
    Future<void> pushTo(String who, String userId) async {
      final before = received.length;
      u.log('TESTDB_PUSH:$userId');
      final end = DateTime.now().add(const Duration(seconds: 90));
      bool got(String kind) =>
          received.skip(before).any((m) => m.data['testdb'] == kind);
      while (DateTime.now().isBefore(end) && !(got('direct') && got('queue'))) {
        await u.wait(1);
      }
      u.check('$who: direct FCM push reaches the app', got('direct'));
      u.check('$who: queued push reaches the app', got('queue'));
      await u.shot('${who}_after_push');
      final logs = await FirebaseFirestore.instance
          .collection('notification_logs')
          .where('userId', isEqualTo: userId)
          .get();
      u.check(
        '$who: queued push also saved in the app\'s notification list',
        logs.docs.any((d) => d.data()['title'] == 'Test DB push (queue)'),
        '${logs.docs.length} records',
      );
    }

    // ── Member ──
    u.step('member_push');
    await u.pinLogin('9000200001', testDbMemberPin);
    u.check('member signed in', u.path == '/', u.path);
    // A fresh install: iOS may hand over the APNs token only after the
    // sign-in. The app must still put this phone's token on the record.
    final m = await u.logDevice(
      'member 9000200001',
      '9000200001',
      waitSeconds: 120,
    );
    u.check('member: this phone has an APNs token', m['apnsToken'] != null);
    u.check(
      'member: this phone\'s token reaches the record after sign-in',
      m['savedMatches'] == true,
      'after ${m['seconds']} s',
    );
    await pushTo('member', '9000200001');
    await u.go('/', seconds: 1);
    await u.push('/notifications', seconds: 5);
    u.check('member sees the queued push in Alerts', u.hasText('Test DB push'));
    await u.shot('member_alerts_after_push');
    u.dumpTexts('member_alerts_after_push');

    // Logout button: the token must leave the user's record.
    await u.go('/', seconds: 1);
    await u.push('/profile', seconds: 3);
    await u.scrollTo(find.text('Logout'));
    await u.tap(find.text('Logout'), seconds: 2, last: true);
    await u.tap(find.text('Yes'), seconds: 6, last: true);
    final after = await FirebaseFirestore.instance
        .doc('users/9000200001')
        .get();
    u.check(
      'member logout removes the push token',
      (after.data()?['fcmToken'] ?? '') == '',
      after.data()?['fcmToken'] == null ? 'removed' : 'still saved',
    );

    // ── Admin ──
    u.step('admin_push');
    await u.emailLogin(testDbAdminEmail, testDbAdminPassword);
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final me = (await FirebaseFirestore.instance.doc('users/$uid').get())
        .data();
    final ok = me?['branchId'] == testDbBranchId;
    u.check('signed-in admin belongs to Test DB', ok, '${me?['branchId']}');
    if (ok) {
      final a = await u.logDevice('branch admin', uid);
      u.check('admin: FCM token saved on the user', a['savedMatches'] == true);
      await pushTo('admin', uid);
    }
    await u.logout();

    await sub.cancel();
    u.summary();
  });
}
