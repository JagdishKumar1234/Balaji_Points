// Daily spin, live in the app on an iOS simulator, in the fictional Demo
// Branch on the LOCAL Firebase emulators (never live data). Drives the real
// screens at a person's pace so it can be watched:
//
//   admin PIN login → Spin screen loads (no permission error) → today's
//   eligible members → this branch's spin rules, with the Spin settings
//   button (each branch admin sets their own) → SPIN NOW → winner →
//   Architect & Engineer: minimum not met, no winner → history calendar →
//   the winner logs in and sees the result on Home → an admin session with
//   no Firebase sign-in is sent to log in again ("Session expired").
//
// The seed sets Demo Branch's own rules: both groups admin manual,
// minimum 5.
//
// Needs the emulators (auth, firestore, functions) seeded by
// functions/scripts/spin_demo_seed.js, then:
//   flutter test integration_test/spin_demo_branch_test.dart -d <simulator> \
//     --dart-define=USE_FIREBASE_EMULATORS=true
// Not part of `flutter test`.
import 'package:balaji_points/config/routes.dart';
import 'package:balaji_points/core/firebase/test_emulators.dart';
import 'package:balaji_points/main.dart' as app;
import 'package:balaji_points/providers/auth_provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

const _branch = 'demo_branch';
const _adminPhone = '9000000900';
const _adminPin = '4321';
const _memberPin = '1234';
const _continueToPin = 'Continue to PIN';
const _tradeQualified = {
  'Arjun Demo',
  'Bala Demo',
  'Chitra Demo',
  'Dinesh Demo',
  'Esha Demo',
  'Faizal Demo',
};
const _notQualified = [
  'Gopi Yesterday',
  'Hari Pending',
  'Indu Unverified',
  'Jai Deleted',
  'Kavin OtherBill',
  'Om Other',
];

final _results = <String>[];

void _log(String s) {
  // ignore: avoid_print
  print('SPIN_E2E_$s');
}

void _check(String name, bool ok, [String detail = '']) {
  _results.add(
    '${ok ? 'PASS' : 'FAIL'} $name${detail.isEmpty ? '' : ' ($detail)'}',
  );
  _log('${ok ? 'PASS' : 'FAIL'}:$name${detail.isEmpty ? '' : ' · $detail'}');
}

String _indiaToday() {
  final india = DateTime.now().toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  String two(int n) => n.toString().padLeft(2, '0');
  return '${india.year}-${two(india.month)}-${two(india.day)}';
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Daily spin in Demo Branch', (tester) async {
    if (!TestEmulators.enabled) {
      fail('Run with --dart-define=USE_FIREBASE_EMULATORS=true');
    }
    tester.testTextInput.register();
    final u = _Ui(tester);
    final today = _indiaToday();

    app.main();
    for (var i = 0; i < 120 && navigatorKey.currentContext == null; i++) {
      await u.wait(0.5);
    }
    await u.wait(4);

    // ── Admin logs in with phone + PIN ──
    _log('STEP:admin_login');
    await u.pinLogin(_adminPhone, _adminPin);
    _check('admin lands on the admin home', u.path == '/admin', u.path);
    _check(
      'admin PIN login gives a Firebase sign-in',
      FirebaseAuth.instance.currentUser?.uid == 'demo_admin',
      '${FirebaseAuth.instance.currentUser?.uid}',
    );

    // ── Spin screen ──
    _log('STEP:spin_screen');
    await u.tap(find.text('More').last, seconds: 2);
    await u.tap(find.text('Spin').last, seconds: 5);
    _check('Spin screen opens', u.has(find.text('Daily Buy Daily Win')));
    _check('no permission-denied error', !u.hasText('permission-denied'));
    _check('no "Error loading data"', !u.has(find.text('Error loading data')));
    await u.scrollTo(find.text('Eligible today'));
    _check(
      "eligible count and minimum come from the branch's spin rules",
      u.has(find.text('Minimum required: 5 · Eligible: 6')),
    );
    for (final name in _tradeQualified) {
      _check('eligible: $name', u.has(find.text(name)));
    }
    for (final name in _notQualified) {
      _check('not eligible: $name', !u.has(find.text(name)));
    }
    // ── Branch rules: the branch admin sets them ──
    _log('STEP:branch_rules');
    await u.scrollTo(find.text('Spin rules'));
    _check(
      'rules note: this branch only, minimum 3 to start',
      u.has(
        find.text(
          'Rules for your branch only. Every branch starts with a minimum '
          'of 3.',
        ),
      ),
    );
    _check(
      'rules show Carpenter & Interior: Admin manual · minimum 5',
      u.has(
        find.text(
          'Carpenter & Interior: Admin manual · minimum 5',
          findRichText: true,
        ),
      ),
    );
    _check(
      'branch admin has the Spin settings button',
      u.has(find.byKey(const ValueKey('admin-spin-settings'))),
    );
    await u.scrollTo(find.text('SPIN NOW'), up: true);
    await u.wait(1);
    _check('ready to spin', u.has(find.text('Ready to spin!')));

    // ── SPIN NOW: Carpenter & Interior ──
    _log('STEP:spin_trade');
    await u.tap(find.text('SPIN NOW'), seconds: 1);
    final tradeDone = await u.waitFor(find.text('Done'), seconds: 20);
    final tradeDoc = await FirebaseFirestore.instance
        .doc('daily_winners/${_branch}_trade_$today')
        .get();
    final tradeWinner = tradeDoc.data()?['carpenterName'] as String? ?? '';
    final tradeWinnerId = tradeDoc.data()?['carpenterId'] as String? ?? '';
    _check('winner dialog appears', tradeDone);
    _check(
      'winner is one of the six who qualified',
      _tradeQualified.contains(tradeWinner),
      tradeWinner,
    );
    _check('winner dialog shows the winner', u.has(find.text(tradeWinner)));
    await u.wait(2);
    await u.tap(find.text('Done'), seconds: 3);
    await u.scrollTo(find.text("Today's winner"));
    _check("Today's winner shows the winner", u.has(find.text(tradeWinner)));
    await u.scrollTo(find.text('SPIN NOW'), up: true);
    _check(
      'no second draw today',
      u.has(find.textContaining('Automatic draw is scheduled')),
    );

    // ── Architect & Engineer: minimum not met ──
    _log('STEP:spin_professional');
    await u.tap(find.text('Architect & Engineer'), seconds: 4);
    await u.scrollTo(find.text('Eligible today'));
    _check(
      'professional: two eligible, minimum 5',
      u.has(find.text('Minimum required: 5 · Eligible: 2')),
    );
    _check('eligible: Latha Architect', u.has(find.text('Latha Architect')));
    _check('eligible: Mani Engineer', u.has(find.text('Mani Engineer')));
    _check('not eligible: Nila Engineer', !u.has(find.text('Nila Engineer')));
    await u.scrollTo(find.text('SPIN NOW'), up: true);
    await u.tap(find.text('SPIN NOW'), seconds: 1);
    _check(
      'below the minimum the server refuses to draw',
      await u.waitFor(
        find.text('At least 5 eligible users are required.'),
        seconds: 10,
      ),
    );
    final proDoc = await FirebaseFirestore.instance
        .doc('daily_winners/${_branch}_professional_$today')
        .get();
    _check('no professional winner below the minimum', !proDoc.exists);
    await u.wait(3);

    // ── History calendar ──
    _log('STEP:history');
    await u.tap(find.byIcon(Icons.history_rounded), seconds: 4);
    _check(
      'history opens without an error',
      !u.hasText('permission-denied') &&
          !u.has(find.text('Error loading data')),
    );
    await u.back();

    // ── The winner sees it on Home ──
    _log('STEP:member_home');
    await u.logout();
    await u.pinLogin(tradeWinnerId, _memberPin);
    _check('winner lands on member Home', u.path == '/', u.path);
    await u.scrollTo(find.text(tradeWinner));
    _check(
      "member Home shows today's winner",
      u.has(find.text(tradeWinner)),
      tradeWinner,
    );

    // ── Admin with no Firebase sign-in is sent to log in again ──
    _log('STEP:admin_without_sign_in');
    await u.logout();
    await u.pinLogin(_adminPhone, _adminPin);
    await FirebaseAuth.instance.signOut(); // as after an old saved session
    await u.go('/splash', seconds: 6);
    _check('sent back to login', u.path == '/login', u.path);
    _check(
      '"Session expired" message',
      u.has(find.text('Session expired. Please login again.')),
    );
    await u.wait(3);

    _log('SUMMARY');
    for (final r in _results) {
      _log('RESULT:$r');
    }
    _log('DONE');
    final failed = _results.where((r) => r.startsWith('FAIL')).toList();
    expect(failed, isEmpty, reason: failed.join('\n'));
  });
}

class _Ui {
  _Ui(this.tester);
  final WidgetTester tester;

  Future<void> wait(num seconds) async {
    final end = DateTime.now().add(
      Duration(milliseconds: (seconds * 1000).round()),
    );
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  BuildContext? get _ctx => navigatorKey.currentContext;
  String get path {
    final c = _ctx;
    if (c == null) return '';
    return GoRouter.of(c).routerDelegate.currentConfiguration.uri.path;
  }

  bool has(Finder f) {
    try {
      return f.evaluate().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  bool hasText(String part) => has(find.textContaining(part));

  Future<bool> waitFor(Finder f, {num seconds = 5}) async {
    final end = DateTime.now().add(
      Duration(milliseconds: (seconds * 1000).round()),
    );
    while (DateTime.now().isBefore(end)) {
      if (has(f)) return true;
      await wait(0.2);
    }
    return has(f);
  }

  Future<void> go(String route, {num seconds = 3}) async {
    final c = _ctx;
    if (c != null) GoRouter.of(c).go(route);
    await wait(seconds);
  }

  Future<void> back() async {
    final c = _ctx;
    if (c != null && GoRouter.of(c).canPop()) {
      GoRouter.of(c).pop();
    } else {
      await navigatorKey.currentState?.maybePop();
    }
    await wait(2);
  }

  Future<bool> tap(Finder f, {num seconds = 2}) async {
    if (!has(f)) {
      _log('MISS:${f.describeMatch(Plurality.zero)}');
      return false;
    }
    final one = f.evaluate().length > 1 ? f.first : f;
    await tester.ensureVisible(one);
    await wait(0.4);
    await tester.tap(one, warnIfMissed: false);
    await wait(seconds);
    return true;
  }

  Future<void> enter(Finder field, String text) async {
    if (!has(field)) {
      _log('MISS:field');
      return;
    }
    await tester.ensureVisible(field);
    await tester.tap(field, warnIfMissed: false);
    await wait(0.3);
    await tester.enterText(field, text);
    await wait(0.6);
  }

  /// Scrolls the screen's main list until [f] is visible.
  Future<void> scrollTo(Finder f, {bool up = false}) async {
    for (var i = 0; i < 12 && !has(f); i++) {
      await _drag(up ? 0.35 : -0.35);
    }
    if (has(f)) {
      await tester.ensureVisible(f.first);
      await wait(0.8);
    }
  }

  Future<void> _drag(double fraction) async {
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.timedDragFrom(
      Offset(size.width / 2, size.height * 0.55),
      Offset(0, size.height * fraction),
      const Duration(milliseconds: 600),
    );
    await wait(0.6);
  }

  Future<void> pickDropdown(int index, String item) async {
    final dropdowns = find.byWidgetPredicate(
      (w) => w is DropdownButtonFormField,
    );
    if (dropdowns.evaluate().length <= index) {
      _log('MISS:dropdown $index');
      return;
    }
    await tester.ensureVisible(dropdowns.at(index));
    await wait(0.4);
    await tester.tap(dropdowns.at(index), warnIfMissed: false);
    await wait(1.2);
    await tester.tap(find.text(item).last, warnIfMissed: false);
    await wait(1.2);
  }

  /// Phone + PIN login, the way a person does it.
  Future<void> pinLogin(String phone, String pin) async {
    await go('/phone-pin-login', seconds: 2);
    await enter(find.byType(TextField).first, phone);
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(0.5);
    await tap(find.text(_continueToPin).last, seconds: 4);
    if (!path.startsWith('/pin-login')) {
      await go('/pin-login?phone=$phone', seconds: 2);
    }
    await enter(find.byType(TextField).first, pin);
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(0.5);
    await tap(find.text('Login').last, seconds: 8);
  }

  Future<void> logout() async {
    final c = _ctx;
    if (c != null) {
      await ProviderScope.containerOf(
        c,
        listen: false,
      ).read(authProvider.notifier).logout();
    }
    await go('/login', seconds: 3);
  }
}
