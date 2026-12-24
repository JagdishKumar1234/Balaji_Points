// Test DB, follow-up flow: runs after testdb_full_flow_test.dart and does
// the steps that need fresh input or many screens: a guest enquiry to the
// Test DB branch, a member bill with photo, an announcement, a broadcast to
// architects only, the admin approving each waiting bill from its details
// page, and what members then see.
//
//   tool/testdb_ui.sh integration_test/testdb_bills_test.dart build/testdb/bills "iPhone 16 Pro"
//
// Needs --dart-define=TESTDB_LIVE=true. Not part of `flutter test`.
// ignore_for_file: depend_on_referenced_packages
import 'dart:ui' as ui;

import 'package:balaji_points/config/routes.dart';
import 'package:balaji_points/main.dart' as app;
import 'package:balaji_points/services/platform/onboarding_prefs.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:integration_test/integration_test.dart';

import 'testdb/testdb_ui.dart';

class FakeImagePicker extends ImagePickerPlatform {
  FakeImagePicker(this.bytes);
  final Uint8List bytes;
  int picks = 0;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    picks++;
    return XFile.fromData(
      bytes,
      name: 'testdb_bill.png',
      mimeType: 'image/png',
    );
  }
}

Future<Uint8List> testBillPhoto() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 600, 800),
    Paint()..color = const Color(0xFFFFFFFF),
  );
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 600, 120),
    Paint()..color = const Color(0xFF0B1F3A),
  );
  final text = TextPainter(
    text: const TextSpan(
      text: 'TEST DB BILL\nSite: Test DB Member Site\nAmount: Rs 33,000',
      style: TextStyle(color: Color(0xFF0B1F3A), fontSize: 38, height: 1.6),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: 560);
  text.paint(canvas, const Offset(24, 170));
  final image = await recorder.endRecording().toImage(600, 800);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Finder inDialog(Finder f) =>
    find.descendant(of: find.byType(AlertDialog), matching: f);

/// The button (not a title) that shows [text].
Finder button(String text) => find.ancestor(
  of: find.text(text),
  matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Test DB: follow-up flow', (tester) async {
    if (!testDbLive) fail('Run with --dart-define=TESTDB_LIVE=true');
    tester.testTextInput.register();
    final u = TestDbUi(tester);
    noNotificationPrompts();
    final picker = FakeImagePicker(await testBillPhoto());
    ImagePickerPlatform.instance = picker;
    late final db = FirebaseFirestore.instance;

    Future<Map<String, dynamic>> doc(String path) async =>
        (await db.doc(path).get()).data() ?? <String, dynamic>{};
    Future<bool> snack(String part, {num seconds = 12}) =>
        u.waitFor(find.textContaining(part), seconds: seconds);

    app.main();
    for (var i = 0; i < 120 && navigatorKey.currentContext == null; i++) {
      await u.wait(0.5);
    }
    await u.wait(5);
    u.catchUiErrors();
    if (u.path == '/onboarding') await OnboardingPrefs.setCompleted();
    await u.logout();

    Future<bool> adminSignIn() async {
      await u.emailLogin(testDbAdminEmail, testDbAdminPassword);
      final uid = FirebaseAuth.instance.currentUser?.uid;
      final me = uid == null ? null : await doc('users/$uid');
      final ok = me?['branchId'] == testDbBranchId;
      u.check('signed-in admin belongs to Test DB', ok, '${me?['branchId']}');
      return ok;
    }

    Future<bool> adminTile(String label) async {
      await u.go('/admin/spin-history', seconds: 1);
      await u.go('/admin', seconds: 3);
      final tile = find.text(label);
      if (!await u.scrollTo(tile)) {
        u.check('dashboard tile "$label"', false, 'not found');
        return false;
      }
      await u.tap(tile, seconds: 5);
      return true;
    }

    Future<void> memberLogout() async {
      await u.go('/', seconds: 1);
      await u.push('/profile', seconds: 3);
      await u.scrollTo(find.text('Logout'));
      await u.tap(find.text('Logout'), seconds: 2, last: true);
      await u.shot('member_logout_confirm');
      await u.tap(find.text('Yes'), seconds: 5, last: true);
      u.check('logout returns to sign-in', u.path == '/login', u.path);
    }

    // ── Member: today's winner, new bill with photo, logout ──
    u.step('member_home_winner');
    await u.pinLogin('9000200001', testDbMemberPin);
    u.check('Murugan lands on home', u.path == '/', u.path);
    await u.scrollTo(find.textContaining("Today's winner"));
    u.check("home shows today's winner (Divya Mohan)", u.hasText('Divya'));
    await u.shot('member_home_winner');
    u.dumpTexts('member_home_winner');

    u.step('member_add_bill');
    await u.go('/', seconds: 1);
    await u.push('/add-bill', seconds: 4);
    u.check(
      'Add Bill opens (profile photo set)',
      !u.hasText('Profile Incomplete'),
    );
    await u.enter(u.field('Bill Amount'), '33000');
    await u.enter(u.field('Site name'), 'Test DB Member Site');
    u.unfocus();
    final billPicks = picker.picks;
    final box = find.byKey(const ValueKey('bill-photo-box'));
    if (await u.scrollTo(box)) {
      await u.tap(box, seconds: 2);
      await u.shot('member_bill_photo_sheet');
      u.dumpTexts('member_bill_photo_sheet');
      if (!await u.tap(find.text('Choose from Gallery'), seconds: 3)) {
        await u.tap(find.byType(ListTile).first, seconds: 3);
      }
    }
    u.check('bill photo attached', picker.picks > billPicks);
    await u.shot('member_add_bill_filled');
    await u.scrollTo(find.text('Submit Bill'));
    await u.tap(button('Submit Bill'), seconds: 12, last: true);
    if (u.has(find.text('Add anyway'))) {
      await u.tapText('Add anyway', seconds: 10);
    }
    await u.shot('member_add_bill_after');
    u.dumpTexts('member_add_bill_after');
    final mine =
        (await db
                .collection('bills')
                .where('carpenterId', isEqualTo: '9000200001')
                .where('status', isEqualTo: 'pending')
                .get())
            .docs
            .where((d) => d.data()['siteName'] == 'Test DB Member Site')
            .toList();
    u.check(
      'member bill saved as pending with photo',
      mine.isNotEmpty &&
          ((mine.first.data()['imageUrl'] ?? '') as String).isNotEmpty,
      mine.isEmpty ? 'none' : 'branch=${mine.first.data()['branchId']}',
    );
    await memberLogout();

    // ── Guest: enquiry to the Test DB branch ──
    u.step('guest_enquiry');
    await u.go('/guest', seconds: 4);
    await u.tap(find.text('Contact'), seconds: 4, last: true);
    await u.tap(find.text('Product enquiry'), seconds: 1);
    var picked = false;
    final anyBranch = find.textContaining('Any branch');
    if (await u.scrollTo(anyBranch)) {
      await u.tap(anyBranch.first, seconds: 2);
      for (var i = 0; i < 4 && !u.hasText('Test DB'); i++) {
        await u.drag(-0.25);
      }
      await u.shot('guest_branch_menu');
      u.dumpTexts('guest_branch_menu');
      picked = await u.tap(
        find.textContaining('Test DB'),
        seconds: 2,
        last: true,
      );
      if (!picked) await u.popTop();
    }
    u.check('guest sees Test DB in the branch list', picked);
    await u.enter(u.field('Your name'), 'Test DB Guest');
    await u.enter(u.field('Mobile number'), '9000200099');
    await u.enter(
      u.field('Message'),
      'Test DB guest enquiry: please call about laminates for a villa.',
    );
    u.unfocus();
    if (picked) {
      await u.scrollTo(find.text('Send enquiry'));
      await u.tap(button('Send enquiry'), seconds: 6, last: true);
      u.check('guest enquiry sent', await snack('Enquiry sent'));
      await u.shot('guest_enquiry_sent');
    }

    // ── Admin ──
    u.step('admin_login');
    if (!await adminSignIn()) {
      u.summary();
      fail('Not the Test DB admin: stopping.');
    }

    u.step('admin_announcement');
    final seeded = await doc('greetings/testdb_live');
    if (await adminTile('Send Greeting')) {
      await u.enter(
        find.byType(TextField).first,
        'Test DB: Christmas Eve offer week. Visit your branch!',
      );
      final fields = find.byType(TextField);
      if (fields.evaluate().length > 1 && seeded['imageUrl'] is String) {
        await u.enter(fields.at(1), seeded['imageUrl'] as String);
      }
      u.unfocus();
      await u.wait(3);
      u.check('photo link previews', !u.hasText('Invalid image URL'));
      await u.shot('admin_announcement_compose');
      await u.scrollTo(find.text('Send Greeting'));
      await u.tap(button('Send Greeting'), seconds: 8, last: true);
      u.check('announcement sent', await snack('sent successfully'));
      await u.shot('admin_announcement_sent');
    }
    final live = await db
        .collection('greetings')
        .where('branchId', isEqualTo: testDbBranchId)
        .where('active', isEqualTo: true)
        .get();
    final newest = live.docs.map((d) => d.data()).toList();
    u.check(
      'one live Test DB announcement: the new one, ends in 24 h',
      live.docs.length == 1 &&
          '${newest.first['message']}'.contains('Christmas Eve') &&
          newest.first['expiresAt'] is Timestamp,
      live.docs.map((d) => d.id).join(', '),
    );

    u.step('admin_broadcast_architects');
    if (await adminTile('Send Notification')) {
      await u.tap(find.text('All members'), seconds: 1);
      await u.tap(find.text('Architect'), seconds: 1);
      await u.enter(u.field('Title'), 'Test DB architects');
      await u.enter(
        find.byType(TextField).last,
        'Test DB: new laminate catalog is in the app.',
      );
      u.unfocus();
      await u.shot('admin_broadcast_filled');
      u.dumpTexts('admin_broadcast_filled');
      final send = find.textContaining('Send to');
      await u.scrollTo(send);
      await u.tap(send, seconds: 3, last: true);
      await u.shot('admin_broadcast_confirm');
      u.dumpTexts('admin_broadcast_confirm');
      await u.tap(inDialog(find.text('Send')), seconds: 10, last: true);
      u.check('broadcast sent', await snack('Sent to'));
      await u.shot('admin_broadcast_after');
      u.dumpTexts('admin_broadcast_after');
    }

    Future<void> approve(String site, String shot, {bool photo = false}) async {
      if (!await adminTile('Pending Bills')) return;
      final row = find.textContaining(site);
      if (!await u.scrollTo(row)) {
        u.check('"$site" waits in Pending Bills', false);
        return;
      }
      await u.tap(row, seconds: 4);
      await u.shot('${shot}_details');
      u.dumpTexts('${shot}_details');
      if (photo) {
        final picture = find.ancestor(
          of: find.byType(Image),
          matching: find.byType(GestureDetector),
        );
        if (await u.scrollTo(find.byType(Image)) &&
            await u.tap(picture.first, seconds: 4)) {
          u.check(
            '"$site" photo opens full screen',
            u.has(find.byType(InteractiveViewer)),
          );
          await u.shot('${shot}_photo');
          await u.popTop(seconds: 2);
        } else {
          u.check('"$site" photo shown on its details', false);
        }
      }
      if (!await u.scrollTo(find.text('Approve'))) {
        u.check('"$site" has an Approve button', false);
        return;
      }
      await u.tap(button('Approve'), seconds: 3, last: true);
      await u.shot('${shot}_confirm');
      u.dumpTexts('${shot}_confirm');
      await u.tap(inDialog(find.text('Approve')), seconds: 8, last: true);
      await u.shot('${shot}_after');
    }

    Future<void> points(String phone, String who, int want) async {
      await u.wait(3);
      final d = await doc('users/$phone');
      u.check(
        '$who now has $want points',
        d['totalPoints'] == want,
        '${d['totalPoints']} ${d['tier']}',
      );
    }

    u.step('approve_senthil_with_photo');
    await approve('Gandhipuram Office', 'senthil', photo: true);
    await points('9000200003', 'Senthil (5400 + ₹1,25,000 at ₹1000)', 5525);

    u.step('approve_prakash');
    await approve('RS Puram House', 'prakash');
    await points('9000200004', 'Prakash (3900 + ₹38,500)', 3938);

    u.step('approve_member_bill');
    await approve('Test DB Member Site', 'murugan', photo: true);
    await points('9000200001', 'Murugan (11500 + ₹33,000)', 11533);

    u.step('approve_admin_entered_bill');
    // Approved at the end of the full flow run.
    await points('9000200011', 'Gopal (0 + ₹25,000)', 25);

    u.step('approved_member_notified');
    final logs = await db
        .collection('notification_logs')
        .where('userId', isEqualTo: '9000200003')
        .get();
    u.check(
      'Senthil (no push token) gets an in-app "bill approved" notice',
      logs.docs.any((d) => '${d.data()['type']}'.contains('pprov')),
      logs.docs.map((d) => d.data()['type']).join(', '),
    );

    u.step('admin_inboxes');
    if (await adminTile('Enquiries')) {
      u.check('member enquiry reaches Test DB admin', u.hasText('40 sheets'));
      u.check(
        'guest enquiry reaches Test DB admin',
        u.hasText('Test DB Guest'),
      );
      await u.shot('admin_enquiries');
      u.dumpTexts('admin_enquiries');
    }
    if (await adminTile('Report issues')) {
      u.check(
        'member issue reaches Test DB admin',
        u.hasText('points not updated'),
      );
      await u.shot('admin_report_issues');
      u.dumpTexts('admin_report_issues');
    }
    if (await adminTile('Notifications')) {
      await u.shot('admin_notifications');
      u.dumpTexts('admin_notifications');
    }
    await u.logout();

    // ── Members see the results ──
    u.step('member_after');
    await u.pinLogin('9000200001', testDbMemberPin);
    u.check('home shows the new announcement', u.hasText('Christmas Eve'));
    u.check(
      'home shows 11533 points',
      u.hasText('11533') || u.hasText('11,533'),
    );
    await u.shot('member_home_after');
    await u.go('/', seconds: 1);
    await u.push('/notifications', seconds: 5);
    u.check('member sees "Bill Approved"', u.hasText('Bill Approved'));
    await u.shot('member_notifications_after');
    u.dumpTexts('member_notifications_after');
    await u.logout();

    u.step('architect_after');
    await u.pinLogin('9000200031', testDbMemberPin);
    await u.go('/', seconds: 1);
    await u.push('/notifications', seconds: 5);
    u.check('architect gets the broadcast', u.hasText('Test DB architects'));
    await u.shot('architect_notifications');
    u.dumpTexts('architect_notifications');
    await u.logout();

    await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    u.summary();
  });
}
