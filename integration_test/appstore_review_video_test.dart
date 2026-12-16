// App Review screen recording (Guideline 2.1 "Information Needed"): drives
// the real app on an iOS simulator through the whole typical flow at a
// person's pace, while tool/appstore_review_video.sh records the screen.
//
// Flow: first launch → guest → create account → "Request sent" → branch
// admin approves it → the new member signs in → profile photo → Add Bill →
// Wallet → Catalogs → Alerts → Draw rules → Report an issue → Delete my
// account.
//
// Runs only against the local Firebase emulators (with functions), seeded by
// functions/scripts/appstore_screenshot_seed.js: every person in it is
// fictional. Photos come from this test (the simulator has no camera).
// Not part of `flutter test`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:balaji_points/config/routes.dart';
import 'package:balaji_points/core/firebase/test_emulators.dart';
import 'package:balaji_points/main.dart' as app;
import 'package:balaji_points/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

// Seeded by appstore_screenshot_seed.js (local only).
const _adminEmail = 'eroad.admin@demo.local';
const _adminPassword = 'Demo@12345';

// The new member made during the recording (fictional, deleted at the end).
const _newName = 'Suresh Babu';
const _newEmail = 'suresh.babu@example.com';
const _newPhone = '9000000207';
const _newPassword = 'Suresh@2026';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('App Review video', (tester) async {
    if (!TestEmulators.enabled || !TestEmulators.screenshots) {
      fail(
        'Run with --dart-define=USE_FIREBASE_EMULATORS=true '
        '--dart-define=SCREENSHOTS=true',
      );
    }
    ImagePickerPlatform.instance = _DemoPhotos();
    // Text goes straight to the app: the iOS keyboard (and its first-use
    // tutorial sheet on a new simulator) never opens and blocks the form.
    tester.testTextInput.register();
    final v = _Video(tester);

    _log('START');
    app.main();
    // Until the app's first screen is up (a cold start can be slow).
    for (var i = 0; i < 120 && navigatorKey.currentContext == null; i++) {
      await v.wait(0.5);
    }
    _log('APP_ON_SCREEN');
    await v.wait(6);

    // ── First launch: onboarding ──
    v.step('onboarding');
    for (var i = 0; i < 4; i++) {
      if (await v.tapIf(find.text('Get started'))) break;
      if (!await v.tapIf(find.text('Next'), seconds: 2)) break;
    }
    await v.wait(3);

    // ── Guest: no login needed ──
    v.step('guest');
    if (!await v.tapIf(find.text('Continue as guest'), seconds: 4)) {
      await v.go('/guest');
    }
    await v.scroll(0.5);
    await v.scroll(-0.5);
    for (final tab in ['Catalogs', 'Branches', 'Contact']) {
      if (!await v.tapIf(find.text(tab).last, seconds: 4)) continue;
      await v.scroll(0.4);
      await v.wait(1);
    }
    await v.tapIf(find.text('Home').last, seconds: 2);

    // ── Create an account ──
    v.step('register');
    await v.go('/login', seconds: 3);
    if (!await v.tapIf(find.text('Create account'), seconds: 4)) {
      await v.go('/register', seconds: 4);
    }
    await v.wait(2);
    await v.type('Full name', _newName);
    await v.type('Email', _newEmail);
    await v.type('Mobile number', _newPhone);
    await v.type('Password', _newPassword);
    await v.type('Confirm password', _newPassword);
    FocusManager.instance.primaryFocus?.unfocus();
    await v.pickDropdown(0, 'Carpenter');
    await v.pickDropdown(1, 'E Road');
    await v.tapIf(find.byType(Checkbox), seconds: 1);
    await v.tapIf(find.text('Create account').last, seconds: 8);
    v.step('request_sent');
    await v.wait(5); // "Request sent", with Delete my account

    // ── Branch admin approves the request ──
    v.step('admin_approve');
    if (!await v.tapIf(find.text('Back to sign in'), seconds: 3)) {
      await v.go('/login', seconds: 3);
    }
    await v.type('Email', _adminEmail);
    await v.type('Password', _adminPassword);
    FocusManager.instance.primaryFocus?.unfocus();
    await v.tapIf(find.text('Sign in').last, seconds: 8);
    await v.wait(3);
    if (!await v.tapIf(find.text('Account requests').first, seconds: 5)) {
      await v.push('/account-requests', seconds: 5);
    }
    final approve = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('approve-'),
    );
    if (await v.tapIf(approve, seconds: 2)) {
      await v.tapIf(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.text('Approve'),
            )
            .last,
        seconds: 4,
      );
      await v.tapIf(find.text('Not now'), seconds: 2);
    }
    await v.wait(2);
    v.step('admin_bills');
    await v.back();
    if (!await v.tapIf(find.text('Bills').last, seconds: 5)) {
      await v.go('/admin', seconds: 4);
    }
    await v.scroll(0.4);
    await v.wait(2);
    await v.logout();

    // ── The new member signs in ──
    v.step('member_login');
    await v.type('Email', _newEmail);
    await v.type('Password', _newPassword);
    FocusManager.instance.primaryFocus?.unfocus();
    await v.tapIf(find.text('Sign in').last, seconds: 10);
    await v.dismissPopups();
    await v.wait(3);

    // Profile photo first: Add Bill needs one.
    v.step('profile_photo');
    await v.push('/edit-profile', seconds: 4);
    await v.tapIf(find.byIcon(Icons.camera_alt_rounded).first, seconds: 3);
    await v.tapIf(find.text('Save Changes'), seconds: 6);
    await v.dismissPopups();
    await v.go('/', seconds: 4);

    // ── Add a bill ──
    v.step('add_bill');
    if (!await v.tapIf(find.text('Add Bill').last, seconds: 4)) {
      await v.go('/add-bill', seconds: 4);
    }
    await v.tapIf(find.byKey(const ValueKey('bill-photo-box')), seconds: 2);
    await v.tapIf(find.text('Select Image'), seconds: 3);
    await v.type('Enter bill amount', '18500');
    await v.type('Site name', 'Anna Nagar villa');
    FocusManager.instance.primaryFocus?.unfocus();
    await v.wait(1);
    await v.tapIf(find.text('Submit Bill').last, seconds: 8);
    await v.dismissPopups();

    // ── Wallet, catalogs, alerts ──
    v.step('wallet');
    if (!await v.tapIf(find.text('Wallet').last, seconds: 5)) {
      await v.go('/wallet', seconds: 5);
    }
    await v.scroll(0.3);
    v.step('catalogs');
    await v.go('/catalogs', seconds: 6);
    await v.scroll(0.4);
    await v.scroll(-0.4);
    if (!await v.tapIf(find.text('Doors').first, seconds: 5)) {
      await v.go('/catalogs/doors', seconds: 5);
    }
    if (!await v.tapIf(find.textContaining('Kan-B').first, seconds: 15)) {
      await v.go('/catalogs/doors/DK51atX1ryCcp9N8jZw7/view', seconds: 15);
    }
    await v.pinchZoom();
    await v.wait(2);
    v.step('alerts');
    await v.go('/', seconds: 3);
    if (!await v.tapIf(find.text('Alerts').last, seconds: 5)) {
      await v.go('/notifications', seconds: 5);
    }

    // ── Daily draw rules ──
    v.step('draw_rules');
    if (!await v.tapIf(find.text('Home').last, seconds: 4)) {
      await v.go('/', seconds: 4);
    }
    final rules = find.text('Draw rules');
    await v.scrollTo(rules);
    if (await v.tapIf(rules, seconds: 4)) {
      await v.scroll(0.5);
      await v.wait(2);
      if (!await v.tapIf(find.text('Close'), seconds: 2)) await v.back();
    }

    // ── Profile: Report an issue, then Delete my account ──
    v.step('report_issue');
    if (!await v.tapIf(find.text('Profile').last, seconds: 4)) {
      await v.go('/profile', seconds: 4);
    }
    final report = find.text('Report an issue');
    await v.scrollTo(report);
    if (await v.tapIf(report, seconds: 4)) {
      await v.wait(2);
      await v.back();
    }
    v.step('delete_account');
    final delete = find.text('Delete my account');
    await v.scrollTo(delete);
    await v.tapIf(delete, seconds: 3);
    await v.tapIf(find.byKey(const ValueKey('delete-account-yes')), seconds: 8);
    await v.wait(4);

    _log('DONE');
    await v.wait(2);
  }, timeout: Timeout.none);
}

void _log(String s) {
  // ignore: avoid_print
  print('REVIEW_VIDEO_$s');
}

/// Person-paced helpers. A missing target is logged (REVIEW_VIDEO_MISS) and
/// skipped, so one change in a screen does not spoil the whole recording.
class _Video {
  _Video(this.tester);
  final WidgetTester tester;

  /// Real time with frames drawn, so animations and network loads finish.
  Future<void> wait(num seconds) async {
    final end = DateTime.now().add(
      Duration(milliseconds: (seconds * 1000).round()),
    );
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  void step(String name) => _log('STEP:$name');

  GoRouter? get _router {
    final c = navigatorKey.currentContext;
    if (c == null) {
      _log('MISS:no screen (app not in front?)');
      return null;
    }
    return GoRouter.of(c);
  }

  Future<void> go(String path, {num seconds = 4}) async {
    _router?.go(path);
    await wait(seconds);
  }

  Future<void> push(String path, {num seconds = 4}) async {
    _router?.push(path);
    await wait(seconds);
  }

  Future<void> back() async {
    final r = _router;
    if (r != null && r.canPop()) {
      r.pop();
    } else {
      await navigatorKey.currentState?.maybePop();
    }
    await wait(2);
  }

  /// Taps [f] if it is on screen (scrolling it into view first).
  Future<bool> tapIf(Finder f, {num seconds = 2}) async {
    Iterable<Element> hits;
    try {
      hits = f.evaluate().toList();
    } catch (_) {
      hits = const []; // e.g. `.last` of nothing
    }
    if (hits.isEmpty) {
      _log('MISS:${f.describeMatch(Plurality.zero)}');
      return false;
    }
    final one = hits.length > 1 ? f.first : f;
    try {
      await tester.ensureVisible(one);
      await wait(0.4);
      await tester.tap(one, warnIfMissed: false);
    } catch (e) {
      _log('MISS:$e');
      return false;
    }
    await wait(seconds);
    return true;
  }

  /// Types into the text field labelled [label], a few letters at a time.
  Future<void> type(String label, String text) async {
    final field = find.ancestor(
      of: find.text(label),
      matching: find.byType(TextField),
    );
    if (field.evaluate().isEmpty) {
      _log('MISS:field $label');
      return;
    }
    final one = field.first;
    await tester.ensureVisible(one);
    await tester.tap(one, warnIfMissed: false);
    await wait(0.3);
    for (var i = 1; i <= text.length; i++) {
      await tester.enterText(one, text.substring(0, i));
      await wait(0.06);
    }
    await wait(0.4);
  }

  /// Opens the [index]th dropdown on the screen and picks [item].
  Future<void> pickDropdown(int index, String item) async {
    // Only the form fields: each one also contains a DropdownButton.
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
    await wait(1.5);
    final option = find.textContaining(item);
    if (option.evaluate().isEmpty) {
      _log('MISS:option $item');
      await tester.tapAt(const Offset(10, 10));
      await wait(1);
      return;
    }
    await tester.tap(option.last, warnIfMissed: false);
    await wait(1.5);
  }

  /// Drags the main list by [fraction] of the screen (negative = up),
  /// slowly, like a finger.
  Future<void> scroll(double fraction) async {
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    final start = Offset(size.width / 2, size.height * 0.6);
    final g = await tester.startGesture(start);
    const steps = 24;
    final dy = -size.height * fraction / steps;
    for (var i = 0; i < steps; i++) {
      await g.moveBy(Offset(0, dy));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await wait(1.2);
  }

  /// Scrolls down until [f] is on screen (at most a few screens).
  Future<void> scrollTo(Finder f) async {
    for (var i = 0; i < 6 && f.evaluate().isEmpty; i++) {
      await scroll(0.4);
    }
    if (f.evaluate().isNotEmpty) {
      await tester.ensureVisible(f.first);
      await wait(1);
    }
  }

  /// Two fingers spreading in the middle of the screen (catalog zoom).
  Future<void> pinchZoom() async {
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    final c = Offset(size.width / 2, size.height / 2);
    final a = await tester.startGesture(c - const Offset(20, 20), pointer: 7);
    final b = await tester.startGesture(c + const Offset(20, 20), pointer: 8);
    for (var i = 0; i < 30; i++) {
      await a.moveBy(const Offset(-3, -3));
      await b.moveBy(const Offset(3, 3));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await wait(2.5);
  }

  /// Closes any welcome / celebration box that opens after sign-in.
  Future<void> dismissPopups() async {
    for (final label in ['Close', 'Not now', 'OK', 'Got it', 'Continue']) {
      final f = find.descendant(
        of: find.byType(Dialog),
        matching: find.text(label),
      );
      if (f.evaluate().isNotEmpty) {
        await tester.tap(f.first, warnIfMissed: false);
        await wait(1.5);
      }
    }
  }

  Future<void> logout() async {
    final ctx = navigatorKey.currentContext;
    if (ctx != null) {
      await ProviderScope.containerOf(
        ctx,
        listen: false,
      ).read(authProvider.notifier).logout();
    }
    await go('/login', seconds: 3);
  }
}

/// Stands in for the photo library: returns a drawn sample bill or a
/// monogram profile photo (no real person or real bill).
class _DemoPhotos extends ImagePickerPlatform {
  int _count = 0;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    _count++;
    // The first photo is the profile photo, then bills.
    final bytes = _count == 1 ? await _monogram() : await _sampleBill();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/demo_photo_$_count.png');
    await file.writeAsBytes(bytes);
    return XFile(file.path, mimeType: 'image/png');
  }

  @override
  Future<XFile?> getImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
  }) => getImageFromSource(source: source);
}

Future<List<int>> _png(
  int w,
  int h,
  void Function(Canvas c, Size s) paint,
) async {
  final rec = ui.PictureRecorder();
  paint(Canvas(rec), Size(w.toDouble(), h.toDouble()));
  final img = await rec.endRecording().toImage(w, h);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void _text(
  Canvas c,
  String s,
  Offset at, {
  double size = 22,
  Color color = const Color(0xFF1F2937),
  FontWeight weight = FontWeight.w500,
  double width = 600,
  TextAlign align = TextAlign.left,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(fontSize: size, color: color, fontWeight: weight),
    ),
    textAlign: align,
    textDirection: TextDirection.ltr,
  )..layout(minWidth: width, maxWidth: width);
  tp.paint(c, at);
}

Future<List<int>> _monogram() => _png(512, 512, (c, s) {
  c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF14213D));
  c.drawCircle(
    s.center(Offset.zero),
    200,
    Paint()..color = const Color(0xFFFCA311),
  );
  _text(
    c,
    'SB',
    Offset(0, s.height / 2 - 70),
    size: 120,
    color: const Color(0xFF14213D),
    weight: FontWeight.w800,
    width: s.width,
    align: TextAlign.center,
  );
});

/// A plainly marked sample bill (no real shop, customer or amount record).
Future<List<int>> _sampleBill() => _png(900, 1200, (c, s) {
  c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFEDE7DA));
  final paper = Rect.fromLTWH(60, 60, s.width - 120, s.height - 120);
  c.drawRect(paper, Paint()..color = Colors.white);
  _text(
    c,
    'SAMPLE BILL',
    const Offset(100, 100),
    size: 44,
    weight: FontWeight.w800,
    width: 700,
  );
  _text(
    c,
    'For the App Review demo only',
    const Offset(100, 160),
    size: 22,
    color: const Color(0xFF6B7280),
    width: 700,
  );
  final line = Paint()
    ..color = const Color(0xFFD1D5DB)
    ..strokeWidth = 2;
  c.drawLine(const Offset(100, 220), const Offset(800, 220), line);
  const rows = [
    ['Plywood 18 mm (8 x 4)', '6'],
    ['Laminate sheet 1 mm', '10'],
    ['Hinges (pair)', '24'],
    ['Drawer channels', '8'],
  ];
  var y = 250.0;
  for (final r in rows) {
    _text(c, r[0], Offset(100, y), width: 520);
    _text(c, r[1], Offset(620, y), width: 180, align: TextAlign.right);
    y += 56;
  }
  c.drawLine(Offset(100, y + 10), Offset(800, y + 10), line);
  _text(
    c,
    'Total items: 48',
    Offset(100, y + 30),
    size: 26,
    weight: FontWeight.w700,
    width: 700,
  );
});
