// Test DB promo walkthrough: a slow, scripted tour of the whole app for the
// promo video, recorded by tool/testdb_ui.sh. Each scene prints
// TESTDB_MARK:<scene>; the runner writes its time into marks.txt so the
// video can be cut by scene.
//
//   cd functions && node scripts/testdb_promo.js --apply && cd ..
//   tool/testdb_ui.sh integration_test/testdb_promo_test.dart build/testdb/promo "iPhone 16 Pro"
//   cd functions && node scripts/testdb_promo.js --restore
//
// Guest catalogs → member home, announcement, Add Bill → admin approves the
// bill and draws today's spin → member sees the points and the winner.
// Writes only to the Test DB branch. Needs --dart-define=TESTDB_LIVE=true.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:balaji_points/config/routes.dart';
import 'package:balaji_points/main.dart' as app;
import 'package:balaji_points/services/platform/onboarding_prefs.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:integration_test/integration_test.dart';

import 'testdb/testdb_ui.dart';

const _member = '9000200001';
const _site = 'Saravanampatti Villa';

class _Picker extends ImagePickerPlatform {
  _Picker(this.bytes);
  final Uint8List bytes;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => XFile.fromData(bytes, name: 'invoice.png', mimeType: 'image/png');
}

/// A plain tax invoice, drawn here so no real bill is used.
Future<Uint8List> _invoice() async {
  const w = 900.0, h = 1200.0;
  const navy = Color(0xFF0B1F3A), gold = Color(0xFFC9A24B);
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder);
  c.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white);
  c.drawRect(const Rect.fromLTWH(0, 0, w, 170), Paint()..color = navy);
  void text(
    String s,
    double x,
    double y,
    double size, {
    Color color = navy,
    FontWeight weight = FontWeight.w400,
  }) {
    TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(color: color, fontSize: size, fontWeight: weight),
        ),
        textDirection: TextDirection.ltr,
      )
      ..layout(maxWidth: w - x - 40)
      ..paint(c, Offset(x, y));
  }

  text('TAX INVOICE', 50, 45, 52, color: Colors.white, weight: FontWeight.w700);
  text('Plywood · Laminates · Hardware', 52, 112, 26, color: gold);
  text('Invoice  INV-2412-0148', 50, 210, 28);
  text('Date  25 Dec 2026', 560, 210, 28);
  text('Site  $_site', 50, 260, 28);
  final line = Paint()
    ..color = navy.withValues(alpha: 0.25)
    ..strokeWidth = 2;
  c.drawLine(const Offset(50, 330), const Offset(w - 50, 330), line);
  const rows = [
    ['18 mm BWP plywood  × 12', '26,400'],
    ['1 mm laminate sheet  × 20', '14,000'],
    ['Soft-close hinges  × 24', '4,800'],
    ['Drawer channels  × 8', '2,800'],
  ];
  var y = 360.0;
  for (final r in rows) {
    text(r[0], 50, y, 30);
    text('₹${r[1]}', 700, y, 30);
    y += 70;
  }
  c.drawLine(Offset(50, y + 10), Offset(w - 50, y + 10), line);
  text('Total', 50, y + 40, 38, weight: FontWeight.w700);
  text('₹48,000', 640, y + 40, 38, weight: FontWeight.w700);
  c.drawRect(
    Rect.fromLTWH(50, h - 150, w - 100, 80),
    Paint()..color = gold.withValues(alpha: 0.18),
  );
  text('Thank you for your purchase', 250, h - 128, 30);
  final image = await recorder.endRecording().toImage(w.toInt(), h.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Finder _inDialog(Finder f) =>
    find.descendant(of: find.byType(AlertDialog), matching: f);

Finder _button(String text) => find.ancestor(
  of: find.text(text),
  matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
);

Finder _keyStarts(String prefix, {List<String> not = const []}) =>
    find.byWidgetPredicate((w) {
      final k = w.key;
      if (k is! ValueKey<String>) return false;
      return k.value.startsWith(prefix) && !not.any(k.value.startsWith);
    });

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Test DB: promo walkthrough', (tester) async {
    if (!testDbLive) fail('Run with --dart-define=TESTDB_LIVE=true');
    tester.testTextInput.register();
    final u = TestDbUi(tester);
    noNotificationPrompts();
    ImagePickerPlatform.instance = _Picker(await _invoice());
    late final db = FirebaseFirestore.instance;
    void mark(String scene) => u.log('TESTDB_MARK:$scene');

    /// Slow scroll, so the video can follow it.
    Future<void> glide(double fraction, {int steps = 1}) async {
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      for (var i = 0; i < steps; i++) {
        await tester.timedDragFrom(
          Offset(size.width / 2, size.height * 0.62),
          Offset(0, size.height * fraction),
          const Duration(milliseconds: 1100),
        );
        await u.wait(1.2);
      }
    }

    /// Types like a person would, a few characters a beat.
    Future<void> type(Finder field, String text) async {
      if (!u.has(field)) {
        u.log('TESTDB_MISS:${u.section}:field for "$text"');
        return;
      }
      try {
        await tester.ensureVisible(field.first);
      } catch (_) {}
      await tester.tap(field.first, warnIfMissed: false);
      await u.wait(0.4);
      for (var i = 1; i <= text.length; i++) {
        await tester.enterText(field.first, text.substring(0, i));
        await u.wait(0.07);
      }
      await u.wait(0.5);
    }

    app.main();
    for (var i = 0; i < 120 && navigatorKey.currentContext == null; i++) {
      await u.wait(0.5);
    }
    await u.wait(5);
    u.catchUiErrors();
    if (u.path == '/onboarding') await OnboardingPrefs.setCompleted();
    await u.logout();
    await u.wait(2);

    // ── Guest: catalogs ──
    u.step('guest');
    mark('login');
    await u.wait(3);
    mark('guest_tap');
    await u.tap(find.text('Continue as guest'), seconds: 4, last: true);
    if (!u.path.startsWith('/guest')) await u.go('/guest', seconds: 4);
    mark('guest_home');
    await u.wait(3);
    await glide(-0.3);
    await u.wait(1.5);
    mark('catalogs');
    if (!await u.tap(find.text('Explore catalogs'), seconds: 4)) {
      await u.tap(find.text('Catalogs'), seconds: 4, last: true);
    }
    await u.wait(2.5);
    mark('catalog_category');
    final laminates = find.text('Laminates');
    if (!await u.tap(laminates, seconds: 4)) {
      await u.tap(_keyStarts('catalog-category-'), seconds: 4);
    }
    await u.wait(2);
    mark('catalog_reader');
    await u.tap(
      _keyStarts('catalog-', not: ['catalog-category-', 'catalog-view-toggle']),
      seconds: 10,
    );
    await u.wait(4);
    await u.shot('promo_catalog_reader');
    mark('catalog_done');
    await u.back(seconds: 1);
    await u.back(seconds: 1);

    // ── Member ──
    u.step('member');
    await u.go('/login', seconds: 2);
    mark('member_login');
    await u.tap(find.text('Login with PIN'), seconds: 2.5, last: true);
    if (!u.path.startsWith('/phone-pin-login')) {
      await u.go('/phone-pin-login', seconds: 2);
    }
    await type(find.byType(TextField).first, _member);
    u.unfocus();
    await u.wait(0.6);
    await u.tap(find.text('Continue to PIN'), seconds: 3, last: true);
    if (!u.path.startsWith('/pin-login')) {
      await u.go('/pin-login?phone=$_member', seconds: 2);
    }
    await type(find.byType(TextField).first, testDbMemberPin);
    u.unfocus();
    await u.wait(0.6);
    await u.tap(find.text('Login'), seconds: 6, last: true);
    u.check('member signed in', u.path == '/', u.path);
    mark('member_home');
    await u.wait(4);
    await u.shot('promo_member_home');
    mark('member_scroll');
    await glide(-0.32, steps: 2);
    await u.wait(1.5);
    final photo = find.byKey(const ValueKey('greeting-photo'));
    if (await u.scrollTo(photo)) {
      await u.wait(1.5);
      mark('announcement');
      await u.tap(photo, seconds: 3.5);
      await u.shot('promo_announcement');
      await u.popTop(seconds: 1.5);
    }
    await u.scrollTop();
    await u.wait(1.5);

    // Add a bill.
    u.step('member_bill');
    mark('add_bill');
    if (!await u.tap(find.text('Add Bill'), seconds: 3.5)) {
      await u.push('/add-bill', seconds: 3.5);
    }
    if (!u.has(u.field('Bill Amount'))) await u.push('/add-bill', seconds: 3);
    await type(u.field('Bill Amount'), '48000');
    await type(u.field('Site name'), _site);
    u.unfocus();
    await u.wait(0.8);
    final box = find.byKey(const ValueKey('bill-photo-box'));
    if (await u.scrollTo(box)) {
      await u.tap(box, seconds: 2);
      if (!await u.tap(find.text('Select Image'), seconds: 3, last: true)) {
        await u.tap(find.byType(ListTile).first, seconds: 3);
      }
    }
    mark('bill_filled');
    await u.wait(2.5);
    await u.shot('promo_bill_filled');
    await u.scrollTo(find.text('Submit Bill'));
    mark('bill_submit');
    await u.tap(_button('Submit Bill'), seconds: 5, last: true);
    if (u.has(find.text('Add anyway'))) {
      await u.tapText('Add anyway', seconds: 4);
    }
    await u.wait(3);
    await u.shot('promo_bill_sent');
    final sent =
        (await db
                .collection('bills')
                .where('carpenterId', isEqualTo: _member)
                .where('status', isEqualTo: 'pending')
                .get())
            .docs
            .where((d) => d.data()['siteName'] == _site)
            .toList();
    u.check('bill waits for the admin', sent.isNotEmpty);

    // Wallet and alerts, then Hindi.
    await u.go('/', seconds: 1);
    mark('wallet');
    await u.push('/wallet', seconds: 4);
    await glide(-0.25);
    await u.wait(1.5);
    await u.go('/', seconds: 1);
    mark('alerts');
    await u.push('/notifications', seconds: 4);
    await u.wait(1);
    await u.go('/', seconds: 1);
    await u.push('/profile', seconds: 3);
    final language = find.byWidgetPredicate((w) => w is DropdownButton<Locale>);
    if (await u.scrollTo(language)) {
      mark('hindi');
      await u.tap(language, seconds: 1.5);
      await u.tap(find.text('हिंदी'), seconds: 2.5, last: true);
      await u.go('/', seconds: 4);
      mark('hindi_home');
      await u.wait(3);
      await u.push('/profile', seconds: 3);
      await u.scrollTo(language);
      await u.tap(language, seconds: 1.5);
      await u.tap(find.text('English'), seconds: 2, last: true);
    }
    await u.logout();

    // ── Branch admin ──
    u.step('admin');
    await u.emailLogin(testDbAdminEmail, testDbAdminPassword);
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final me = (await db.doc('users/$uid').get()).data();
    if (me?['branchId'] != testDbBranchId) {
      u.check('signed-in admin belongs to Test DB', false);
      u.summary();
      fail('Not the Test DB admin: stopping.');
    }
    await u.go('/admin', seconds: 3);
    mark('admin_dashboard');
    await u.wait(4);
    await u.shot('promo_admin_dashboard');
    mark('pending_bills');
    final tile = find.text('Pending Bills');
    await u.scrollTo(tile);
    await u.tap(tile, seconds: 4);
    await u.wait(1.5);
    final row = find.textContaining(_site);
    if (await u.scrollTo(row)) {
      mark('bill_details');
      await u.tap(row, seconds: 3.5);
      final picture = find.ancestor(
        of: find.byType(Image),
        matching: find.byType(GestureDetector),
      );
      if (await u.scrollTo(find.byType(Image))) {
        mark('bill_photo');
        await u.tap(picture.first, seconds: 3.5);
        await u.popTop(seconds: 1.5);
      }
      if (await u.scrollTo(find.text('Approve'))) {
        mark('approve');
        await u.tap(_button('Approve'), seconds: 2.5, last: true);
        await u.tap(_inDialog(find.text('Approve')), seconds: 4, last: true);
        mark('approved');
        await u.wait(3);
        await u.shot('promo_approved');
      }
    }
    final pts = (await db.doc('users/$_member').get()).data()?['totalPoints'];
    u.check('points added on approval', pts is num && pts > 11500, '$pts');

    // Today's spin.
    u.step('spin');
    await u.go('/admin/spin-history', seconds: 1);
    await u.go('/admin', seconds: 2);
    final spinTile = find.text('Spin');
    await u.scrollTo(spinTile);
    mark('spin');
    await u.tap(spinTile, seconds: 4);
    await u.wait(1.5);
    final spin = find.byKey(const ValueKey('admin-spin-button'));
    if (await u.tap(spin, seconds: 1)) {
      mark('spinning');
      final won = await u.waitFor(
        find.byKey(const ValueKey('admin-spin-win-dialog')),
        seconds: 20,
      );
      u.check('spin picks a winner', won);
      mark('winner');
      await u.wait(4);
      await u.shot('promo_winner');
      await u.tap(find.text('Done'), seconds: 2);
    }
    await u.logout();

    // ── Member again: points and the winner ──
    u.step('member_after');
    await u.pinLogin(_member, testDbMemberPin);
    mark('member_after');
    await u.wait(3);
    final winner = find.textContaining("Today's winner");
    if (await u.scrollTo(winner)) {
      mark('member_winner');
      await u.wait(4);
      await u.shot('promo_member_winner');
    }
    mark('end');
    await u.wait(2);
    await u.logout();
    u.summary();
  });
}
