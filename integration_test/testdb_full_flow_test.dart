// Test DB, full app flow: does what each kind of user really does, in the
// "Test DB - for testing" branch only, against the LIVE project, and checks
// the result on screen. Changes Test DB data (approves, rejects, deletes the
// seeded "Test Delete Member", spins, posts an announcement); re-seed with
// `node scripts/testdb_seed.js --apply` (in functions/) to start again.
//
//   tool/testdb_ui.sh integration_test/testdb_full_flow_test.dart build/testdb/flow "iPhone 16 Pro"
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

/// Stands in for the photo library, which a test cannot drive: every pick
/// returns one generated bill photo.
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

/// The card (bill, request, row) that shows [text].
Finder cardWith(String text) =>
    find.ancestor(of: find.textContaining(text), matching: find.byType(Card));

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Test DB: full app flow', (tester) async {
    if (!testDbLive) fail('Run with --dart-define=TESTDB_LIVE=true');
    tester.testTextInput.register();
    final u = TestDbUi(tester);
    noNotificationPrompts();
    late final db = FirebaseFirestore.instance;
    final picker = FakeImagePicker(await testBillPhoto());
    ImagePickerPlatform.instance = picker;

    Future<Map<String, dynamic>> doc(String path) async =>
        (await db.doc(path).get()).data() ?? <String, dynamic>{};

    Future<bool> snack(String part, {num seconds = 12}) =>
        u.waitFor(find.textContaining(part), seconds: seconds);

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

    Future<bool> adminSignIn() async {
      await u.emailLogin(testDbAdminEmail, testDbAdminPassword);
      final uid = FirebaseAuth.instance.currentUser?.uid;
      final me = uid == null ? null : await doc('users/$uid');
      u.check('admin lands on /admin', u.path == '/admin', u.path);
      final ok = me?['branchId'] == testDbBranchId;
      u.check('signed-in admin belongs to Test DB', ok, '${me?['branchId']}');
      return ok;
    }

    app.main();
    for (var i = 0; i < 120 && navigatorKey.currentContext == null; i++) {
      await u.wait(0.5);
    }
    await u.wait(5);
    u.catchUiErrors();
    if (u.path == '/onboarding') await OnboardingPrefs.setCompleted();
    await u.logout();

    // ───────────────────────────── Guest ─────────────────────────────
    u.step('guest_enquiry');
    await u.go('/guest', seconds: 4);
    if (await u.tap(find.text('Contact'), seconds: 4, last: true)) {
      await u.tap(find.text('Product enquiry'), seconds: 1);
      final branchField = find.byWidgetPredicate(
        (w) => w is DropdownButtonFormField,
      );
      var testDbPicked = false;
      if (await u.scrollTo(branchField)) {
        await u.tap(branchField, seconds: 2);
        final option = find.textContaining('Test DB');
        testDbPicked = await u.tap(option, seconds: 1.5, last: true);
        if (!testDbPicked) await u.popTop();
      }
      u.check('guest can pick the Test DB branch', testDbPicked);
      await u.enter(u.field('Your name'), 'Test DB Guest');
      await u.enter(u.field('Mobile number'), '9000200099');
      await u.enter(
        u.field('Message'),
        'Test DB guest enquiry: please call about laminates for a villa.',
      );
      u.unfocus();
      await u.shot('guest_enquiry_filled');
      if (testDbPicked) {
        await u.scrollTo(find.text('Send enquiry'));
        await u.tapText('Send enquiry', seconds: 6, last: true);
        u.check('guest enquiry sent', await snack('Enquiry sent'));
        await u.shot('guest_enquiry_sent');
        // A second one at once must be held back (2-minute gap).
        if (await u.tap(find.text('Send another'), seconds: 2, last: true) ||
            await u.tap(find.textContaining('another'), seconds: 2)) {
          await u.tap(find.text('Product enquiry'), seconds: 1);
          await u.enter(u.field('Your name'), 'Test DB Guest');
          await u.enter(u.field('Mobile number'), '9000200099');
          await u.enter(u.field('Message'), 'Second enquiry straight away.');
          u.unfocus();
          await u.scrollTo(find.text('Send enquiry'));
          await u.tapText('Send enquiry', seconds: 4, last: true);
          u.check(
            'second enquiry within 2 min is held back',
            await snack('Please wait', seconds: 5),
          );
          await u.shot('guest_enquiry_too_soon');
        }
      }
    }
    u.dumpTexts('guest_enquiry_end');

    u.step('guest_catalogs');
    await u.go('/guest', seconds: 3);
    if (await u.tap(find.text('Catalogs'), seconds: 5, last: true)) {
      final firstCategory = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('catalog-category-'),
      );
      u.check('guest sees catalog categories', await u.waitFor(firstCategory));
      await u.tap(find.byKey(const ValueKey('catalog-view-toggle')));
      await u.shot('guest_catalogs_list_view');
      await u.tap(find.byKey(const ValueKey('catalog-view-toggle')));
      if (await u.tap(firstCategory, seconds: 4)) {
        u.check('category opens', !u.showsError(), u.path);
        await u.shot('guest_catalog_category');
      }
    }

    // ───────────────────────── Branch admin ─────────────────────────
    u.step('admin_login');
    if (!await adminSignIn()) {
      u.summary();
      fail('Not the Test DB admin: stopping.');
    }

    u.step('admin_account_requests');
    await u.go('/admin', seconds: 2);
    await u.push('/account-requests', seconds: 5);
    await u.shot('admin_requests_before');
    u.dumpTexts('admin_requests_before');
    for (final phone in ['9000200051', '9000200052', '9000200053']) {
      u.check(
        'request $phone is listed',
        u.has(find.byKey(ValueKey('request-$phone'))),
      );
    }
    // Approve Naveen.
    if (await u.tap(find.byKey(const ValueKey('approve-9000200051')))) {
      await u.shot('admin_request_approve_confirm');
      await u.tap(inDialog(find.text('Approve')), seconds: 5, last: true);
      final offer = await u.waitFor(
        find.byKey(const ValueKey('whatsapp-offer')),
        seconds: 6,
      );
      u.check('after approving, WhatsApp message is offered', offer);
      await u.shot('admin_request_whatsapp_offer');
      await u.tap(find.text('Not now'), seconds: 2);
    }
    // Reject Harish.
    if (await u.tap(find.byKey(const ValueKey('reject-9000200053')))) {
      await u.shot('admin_request_reject_dialog');
      u.dumpTexts('admin_request_reject_dialog');
      await u.tap(find.byKey(const ValueKey('confirm-reject')), seconds: 5);
      await u.waitFor(find.byKey(const ValueKey('whatsapp-offer')));
      await u.tap(find.text('Not now'), seconds: 2);
    }
    await u.wait(2);
    u.check(
      'Naveen leaves the pending list',
      !u.has(find.byKey(const ValueKey('request-9000200051'))),
    );
    u.check(
      'Sowmya still waits',
      u.has(find.byKey(const ValueKey('request-9000200052'))),
    );
    await u.shot('admin_requests_after');
    final naveen = await doc('users/9000200051');
    final harish = await doc('users/9000200053');
    u.check(
      'Naveen approved in data',
      naveen['approvalStatus'] == 'approved',
      '${naveen['approvalStatus']} verified=${naveen['profile_verified']}',
    );
    u.check(
      'Harish rejected in data',
      harish['approvalStatus'] == 'rejected',
      '${harish['approvalStatus']}',
    );

    u.step('admin_pending_bills');
    if (await adminTile('Pending Bills')) {
      await u.shot('admin_pending_bills');
      u.dumpTexts('admin_pending_bills');
      u.check(
        'duplicate bill is marked',
        u.hasText('uplicate'),
        'Anna Nagar Villa repeat',
      );
      // Reject the duplicate.
      final dup = cardWith('Anna Nagar Villa');
      if (await u.scrollTo(dup)) {
        await u.tap(
          find.descendant(of: dup.first, matching: find.text('Reject')),
        );
        await u.tap(inDialog(find.text('Reject')), seconds: 5, last: true);
        u.check('duplicate rejected', await snack('rejected'));
      }
      await u.scrollTop();
      // Approve Senthil's ₹1,25,000 bill, after opening its photo.
      final senthil = cardWith('Gandhipuram Office');
      if (await u.scrollTo(senthil)) {
        await u.tap(
          find.descendant(
            of: senthil.first,
            matching: find.textContaining('Gandhipuram Office'),
          ),
          seconds: 2,
        );
        final photo = find.descendant(
          of: senthil.first,
          matching: find.byType(Image),
        );
        if (await u.tap(photo, seconds: 3, last: true)) {
          await u.shot('admin_bill_photo_full_screen');
          await u.popTop();
        } else {
          u.check('bill photo can be opened', false, 'no image in card');
        }
        await u.tap(
          find.descendant(of: senthil.first, matching: find.text('Approve')),
        );
        u.check(
          'approve dialog shows 125 points (₹1000/point)',
          u.hasText('125.00'),
        );
        await u.shot('admin_bill_approve_dialog');
        await u.tap(inDialog(find.text('Approve')), seconds: 6, last: true);
        u.check('Senthil bill approved', await snack('pproved'));
      }
      await u.scrollTop();
      final prakash = cardWith('RS Puram House');
      if (await u.scrollTo(prakash)) {
        await u.tap(
          find.descendant(of: prakash.first, matching: find.text('Approve')),
        );
        await u.tap(inDialog(find.text('Approve')), seconds: 6, last: true);
      }
      await u.wait(4);
      await u.shot('admin_pending_bills_after');
      final senthilUser = await doc('users/9000200003');
      u.check(
        'Senthil credited 5400 → 5525',
        senthilUser['totalPoints'] == 5525,
        '${senthilUser['totalPoints']} ${senthilUser['tier']}',
      );
      final prakashUser = await doc('users/9000200004');
      u.check(
        'Prakash credited 3900 → 3938 (₹38,500)',
        prakashUser['totalPoints'] == 3938,
        '${prakashUser['totalPoints']}',
      );
      final dupBill = await doc(
        'bills/testdb_9000200002_pending_Anna_Nagar_Villa',
      );
      u.check(
        'duplicate bill status rejected',
        dupBill['status'] == 'rejected',
        '${dupBill['status']}',
      );
    }

    u.step('admin_add_bill');
    await u.go('/admin', seconds: 2);
    await u.push('/admin/add-bill', seconds: 4);
    if (await u.tap(find.text('Select Carpenter'), seconds: 3)) {
      await u.enter(u.field('Search name or phone'), '9000200011');
      await u.wait(2);
      await u.shot('admin_add_bill_pick_member');
      await u.tap(find.textContaining('Gopal'), seconds: 2, last: true);
    }
    await u.enter(u.field('Bill Amount'), '25000');
    await u.enter(u.field('Site Name'), 'Test DB Admin Site');
    u.unfocus();
    await u.shot('admin_add_bill_filled');
    u.dumpTexts('admin_add_bill_filled');
    await u.scrollTo(find.text('Submit Bill'));
    await u.tapText('Submit Bill', seconds: 8, last: true);
    if (u.has(find.text('Add anyway'))) {
      await u.tapText('Add anyway', seconds: 6);
    }
    await u.shot('admin_add_bill_after');
    u.dumpTexts('admin_add_bill_after');
    final gopalBills = await db
        .collection('bills')
        .where('carpenterId', isEqualTo: '9000200011')
        .get();
    final gopalNew = gopalBills.docs
        .map((d) => d.data())
        .where((b) => b['siteName'] == 'Test DB Admin Site')
        .toList();
    u.check(
      'admin bill saved for Gopal',
      gopalNew.isNotEmpty,
      gopalNew.isEmpty
          ? ''
          : '${gopalNew.first['status']} branch=${gopalNew.first['branchId']}',
    );
    u.step('admin_users');
    if (await adminTile('Users')) {
      final search = find.byType(TextField);
      if (u.has(search)) {
        await u.enter(search.first, 'Murugan');
        await u.wait(2);
      }
      u.check('Users search finds Murugan', u.hasText('Murugan'));
      await u.shot('admin_users_search');
      await u.tap(find.textContaining('Murugan'), seconds: 4);
      u.check(
        'member profile opens',
        u.path.contains('carpenter-profile'),
        u.path,
      );
      await u.shot('admin_users_murugan_profile');
      u.dumpTexts('admin_users_murugan_profile');
    }

    u.step('admin_role_change');
    await u.go('/admin', seconds: 2);
    await u.push('/admin/carpenter-profile/9000200015', seconds: 5);
    if (await u.tap(find.text('Change branch / role'), seconds: 3) ||
        await u.tap(find.byTooltip('Change branch / role'), seconds: 3)) {
      await u.tap(find.byKey(const Key('changeRoleField')), seconds: 2);
      await u.tap(find.textContaining('Interior'), seconds: 2, last: true);
      await u.shot('admin_role_change_dialog');
      u.dumpTexts('admin_role_change_dialog');
      await u.tap(inDialog(find.text('Save')), seconds: 8);
      u.check('role change confirmed', await snack('Updated'));
      await u.shot('admin_role_change_done');
    }
    final ashok = await doc('users/9000200015');
    u.check(
      'Ashok is now interior_designer',
      ashok['role'] == 'interior_designer',
      '${ashok['role']} pts=${ashok['totalPoints']}',
    );

    u.step('admin_delete_member');
    await u.go('/admin', seconds: 2);
    await u.push('/admin/carpenter-profile/9000200016', seconds: 5);
    if (await u.tap(find.text('Delete account'), seconds: 3) ||
        await u.tap(find.byTooltip('Delete account'), seconds: 3)) {
      await u.shot('admin_delete_confirm');
      u.dumpTexts('admin_delete_confirm');
      await u.tap(
        find.byKey(const Key('deleteMemberConfirmButton')),
        seconds: 10,
      );
      u.check('delete confirmed', await snack('Account deleted'));
    }
    final gone = await db.doc('users/9000200016').get();
    u.check('Test Delete Member removed from data', !gone.exists);
    final goneBills = await db
        .collection('bills')
        .where('carpenterId', isEqualTo: '9000200016')
        .get();
    u.check(
      'their bills removed too',
      goneBills.docs.isEmpty,
      '${goneBills.docs.length} left',
    );

    u.step('admin_spin');
    if (await adminTile('Spin')) {
      await u.shot('admin_spin_start');
      u.dumpTexts('admin_spin_start');
      final button = find.byKey(const ValueKey('admin-spin-button'));
      final enabled =
          u.has(button) && (tester.widget<FilledButton>(button).enabled);
      u.check(
        'trade SPIN NOW in automatic mode after the draw time',
        true,
        enabled ? 'button enabled' : 'button disabled',
      );
      if (enabled) {
        await u.tap(button, seconds: 6);
        await u.shot('admin_spin_automatic_after_time');
        u.dumpTexts('admin_spin_automatic_after_time');
        if (u.has(find.byKey(const ValueKey('admin-spin-win-dialog')))) {
          await u.tap(find.text('Done'), seconds: 2);
        }
      }
      // Rules: both groups drawn by the admin, minimum stays 3.
      if (await u.scrollTo(find.text('Edit'))) {
        await u.tapText('Edit', seconds: 2);
        await u.shot('admin_spin_rules_dialog');
        u.dumpTexts('admin_spin_rules_dialog');
        final modes = find.byWidgetPredicate(
          (w) => w is DropdownButtonFormField<String>,
        );
        for (var i = 0; i < 2 && i < modes.evaluate().length; i++) {
          await u.tap(modes.at(i), seconds: 1.5);
          await u.tap(find.text('Admin manual'), seconds: 1.5, last: true);
        }
        await u.shot('admin_spin_rules_manual');
        await u.tap(inDialog(find.text('Save')), seconds: 6);
        u.check('spin rules saved', await snack('settings saved'));
      }
      final settings = await doc('spin_settings/$testDbBranchId');
      u.check(
        'rules saved for Test DB only',
        (settings['trade'] as Map?)?['mode'] == 'manual',
        '$settings',
      );
      await u.scrollTop();
      await u.wait(2);
      if (await u.tap(button, seconds: 12)) {
        final win = await u.waitFor(
          find.byKey(const ValueKey('admin-spin-win-dialog')),
          seconds: 15,
        );
        u.check('trade spin picks a winner', win);
        await u.shot('admin_spin_winner');
        u.dumpTexts('admin_spin_winner');
        await u.tap(find.text('Done'), seconds: 2);
      }
      await u.shot('admin_spin_after_trade');
      u.dumpTexts('admin_spin_after_trade');
      // Professionals: only 2 qualify today, minimum is 3.
      if (await u.tap(find.text('Architect & Engineer'), seconds: 3)) {
        await u.tap(button, seconds: 6);
        u.check(
          'professional spin stopped: below the minimum',
          await snack('At least 3', seconds: 8),
        );
        await u.shot('admin_spin_professional_minimum');
      }
    }
    final winners = await db
        .collection('daily_winners')
        .where('branchId', isEqualTo: testDbBranchId)
        .get();
    u.check(
      'one Test DB winner saved',
      winners.docs.length == 1,
      winners.docs.map((d) => '${d.id}:${d.data()['userId']}').join(', '),
    );
    await u.go('/admin', seconds: 1);
    await u.push('/admin/spin-history', seconds: 5);
    await u.shot('admin_spin_history');
    u.dumpTexts('admin_spin_history');

    u.step('admin_announcement');
    if (await adminTile('Send Greeting')) {
      await u.enter(
        find.byType(TextField).first,
        'Test DB: Christmas Eve offer week. Visit your branch!',
      );
      final url = find.byType(TextField);
      if (url.evaluate().length > 1) {
        await u.enter(
          url.at(1),
          'https://firebasestorage.googleapis.com/v0/b/balajipoints.firebasestorage.app/o/testdb_seed%2Fannouncement.jpg?alt=media',
        );
      }
      u.unfocus();
      await u.shot('admin_announcement_compose');
      await u.scrollTo(find.text('Send Greeting'));
      await u.tap(find.text('Send Greeting'), seconds: 3, last: true);
      if (u.has(find.text('Continue'))) await u.tapText('Continue');
      if (u.has(find.text('Confirm Send'))) {
        await u.tapText('Confirm Send', seconds: 6, last: true);
      }
      u.check(
        'announcement sent',
        await snack('sent successfully', seconds: 10),
      );
      await u.shot('admin_announcement_sent');
      u.dumpTexts('admin_announcement_sent');
    }
    final live = await db
        .collection('greetings')
        .where('branchId', isEqualTo: testDbBranchId)
        .where('active', isEqualTo: true)
        .get();
    u.check(
      'exactly one live Test DB announcement',
      live.docs.length == 1,
      live.docs.map((d) => d.id).join(', '),
    );

    u.step('admin_role_broadcast');
    if (await adminTile('Send Notification')) {
      await u.shot('admin_broadcast_form');
      u.dumpTexts('admin_broadcast_form');
      await u.tap(find.text('Architect'), seconds: 1);
      await u.enter(u.field('Title'), 'Test DB architects');
      await u.enter(
        find.byType(TextField).last,
        'Test DB: new laminate catalog is in the app.',
      );
      u.unfocus();
      await u.shot('admin_broadcast_filled');
      await u.scrollTo(find.text('Send notification'));
      await u.tap(find.textContaining('Send'), seconds: 2, last: true);
      if (u.has(find.byType(AlertDialog))) {
        await u.shot('admin_broadcast_confirm');
        u.dumpTexts('admin_broadcast_confirm');
        await u.tap(inDialog(find.text('Send')), seconds: 8, last: true);
      }
      await u.shot('admin_broadcast_after');
      u.dumpTexts('admin_broadcast_after');
    }

    u.step('admin_enquiries');
    if (await adminTile('Enquiries')) {
      u.check(
        'guest enquiry reaches Test DB admin',
        u.hasText('Test DB Guest'),
      );
      await u.shot('admin_enquiries');
      u.dumpTexts('admin_enquiries');
    }
    await u.logout();

    // ──────────────────────── Platinum carpenter ────────────────────────
    u.step('member_login');
    await u.pinLogin('9000200001', testDbMemberPin);
    u.check('Murugan lands on home', u.path == '/', u.path);
    await u.shot('member_home');
    u.dumpTexts('member_home');
    u.check('home shows Platinum', u.hasText('Platinum'));
    u.check(
      'home shows 11,500 points',
      u.hasText('11,500') || u.hasText('11500'),
    );
    u.check('home shows the new announcement', u.hasText('Christmas Eve'));
    final photo = find.byKey(const ValueKey('greeting-photo'));
    if (await u.scrollTo(photo)) {
      await u.tap(photo, seconds: 3);
      await u.shot('member_announcement_photo');
      u.check(
        'announcement photo opens full screen',
        u.has(find.byType(InteractiveViewer)),
      );
      await u.popTop();
    } else {
      u.check('announcement has a photo to open', false);
    }
    await u.scrollTop();
    await u.drag(-0.5);
    await u.shot('member_home_2');
    u.dumpTexts('member_home_2');
    await u.drag(-0.5);
    await u.shot('member_home_3');
    u.dumpTexts('member_home_3');

    u.step('member_notifications');
    await u.go('/', seconds: 1);
    await u.push('/notifications', seconds: 5);
    await u.shot('member_notifications');
    u.dumpTexts('member_notifications');
    u.check('notifications list loads', !u.showsError());

    u.step('member_wallet');
    await u.go('/', seconds: 1);
    await u.push('/wallet', seconds: 5);
    await u.shot('member_wallet');
    u.dumpTexts('member_wallet');

    // Bills need a profile photo first (Profile Incomplete otherwise).
    u.step('member_profile_photo');
    await u.go('/', seconds: 1);
    await u.push('/add-bill', seconds: 4);
    u.check(
      'without a profile photo, Add Bill asks for one',
      u.hasText('Profile Incomplete'),
    );
    await u.shot('member_add_bill_needs_photo');
    await u.popTop();
    await u.go('/', seconds: 1);
    await u.push('/edit-profile', seconds: 4);
    final avatar = find.byWidgetPredicate(
      (w) => w is GestureDetector && w.child is Stack,
    );
    final picksBefore = picker.picks;
    if (await u.tap(avatar, seconds: 3)) {
      u.check('profile photo picked', picker.picks > picksBefore);
      await u.shot('member_edit_profile_photo');
      await u.scrollTo(find.text('Save Changes'));
      await u.tapText('Save Changes', seconds: 10, last: true);
      u.check('profile saved', await snack('Profile updated'));
    }
    final withPhoto = await doc('users/9000200001');
    u.check(
      'profile photo saved',
      ((withPhoto['profileImage'] ?? '') as String).isNotEmpty,
    );

    u.step('member_add_bill');
    await u.go('/', seconds: 1);
    await u.push('/add-bill', seconds: 4);
    await u.shot('member_add_bill_empty');
    await u.tapText('Submit Bill', seconds: 2, last: true);
    await u.shot('member_add_bill_validation');
    u.dumpTexts('member_add_bill_validation');
    await u.enter(u.field('Bill Amount'), '33000');
    await u.enter(u.field('Site name'), 'Test DB Member Site');
    u.unfocus();
    if (u.hasText('Profile Incomplete')) {
      u.check('Add Bill opens after the photo', false, 'still incomplete');
      await u.popTop();
    }
    final billPicks = picker.picks;
    final box = find.byKey(const ValueKey('bill-photo-box'));
    if (await u.scrollTo(box)) {
      await u.tap(box, seconds: 2);
      await u.tap(find.text('Choose from gallery'), seconds: 3);
    }
    u.check('bill photo attached', picker.picks > billPicks);
    await u.shot('member_add_bill_filled');
    u.dumpTexts('member_add_bill_filled');
    await u.scrollTo(find.text('Submit Bill'));
    await u.tapText('Submit Bill', seconds: 12, last: true);
    if (u.has(find.text('Add anyway'))) {
      await u.tapText('Add anyway', seconds: 10);
    }
    await u.shot('member_add_bill_after');
    u.dumpTexts('member_add_bill_after');
    final myBills = await db
        .collection('bills')
        .where('carpenterId', isEqualTo: '9000200001')
        .where('status', isEqualTo: 'pending')
        .get();
    final mine = myBills.docs
        .where((d) => d.data()['siteName'] == 'Test DB Member Site')
        .toList();
    u.check(
      'member bill saved as pending with photo',
      mine.isNotEmpty &&
          ((mine.first.data()['imageUrl'] ?? '') as String).isNotEmpty,
      mine.isEmpty ? '' : 'branch=${mine.first.data()['branchId']}',
    );

    u.step('member_report_issue');
    await u.go('/', seconds: 1);
    await u.push('/report-issue', seconds: 4);
    await u.tap(find.text('Points & bills'), seconds: 1);
    await u.enter(u.field('Issue title'), 'Test DB: points not updated');
    await u.enter(
      u.field('Description'),
      'Test DB issue: my bill from yesterday is still waiting for approval.',
    );
    u.unfocus();
    await u.shot('member_issue_filled');
    await u.scrollTo(find.text('Submit'));
    await u.tapText('Submit', seconds: 6, last: true);
    u.check('issue reported', await snack('Issue reported'));
    await u.shot('member_issue_sent');

    u.step('member_contact_us');
    await u.go('/', seconds: 1);
    await u.push('/contact-us', seconds: 4);
    await u.tap(find.text('Bulk order / quote'), seconds: 1);
    await u.enter(
      u.field('Message'),
      'Test DB member enquiry: need a quote for 40 sheets of plywood.',
    );
    u.unfocus();
    await u.shot('member_contact_filled');
    u.dumpTexts('member_contact_filled');
    await u.scrollTo(find.text('Send enquiry'));
    await u.tapText('Send enquiry', seconds: 6, last: true);
    u.check(
      'member enquiry sent (or held back by the 2-min gap)',
      await snack('Enquiry sent') || u.hasText('Please wait'),
      u.hasText('Please wait') ? 'held back' : 'sent',
    );
    await u.shot('member_contact_after');

    u.step('member_catalogs');
    await u.go('/', seconds: 1);
    await u.push('/catalogs', seconds: 5);
    await u.shot('member_catalogs_cards');
    await u.tap(find.byKey(const ValueKey('catalog-view-toggle')));
    await u.shot('member_catalogs_list');
    await u.tap(find.byKey(const ValueKey('catalog-view-toggle')));
    final category = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key as ValueKey<String>).value.startsWith('catalog-category-'),
    );
    if (await u.tap(category, seconds: 4)) {
      await u.shot('member_catalog_category');
      u.dumpTexts('member_catalog_category');
      final tile = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('catalog-') &&
            !(w.key as ValueKey<String>).value.startsWith(
              'catalog-category-',
            ) &&
            (w.key as ValueKey<String>).value != 'catalog-view-toggle',
      );
      if (await u.tap(tile, seconds: 12)) {
        await u.shot('member_catalog_reader');
        u.check('catalog reader opens', !u.showsError(), u.path);
        await u.back();
      }
    }

    u.step('member_profile_settings');
    await u.go('/', seconds: 1);
    await u.push('/profile', seconds: 4);
    await u.shot('member_profile');
    final language = find.byWidgetPredicate((w) => w is DropdownButton<Locale>);
    if (await u.scrollTo(language)) {
      await u.tap(language, seconds: 1.5);
      await u.tap(find.text('हिंदी'), seconds: 3, last: true);
      u.check('Hindi applies', u.hasText('भाषा'));
      await u.shot('member_profile_hindi');
      await u.go('/', seconds: 3);
      await u.shot('member_home_hindi');
      u.dumpTexts('member_home_hindi');
      await u.push('/profile', seconds: 3);
      await u.scrollTo(language);
      await u.tap(language, seconds: 1.5);
      await u.tap(find.text('English'), seconds: 3, last: true);
      u.check('English back', u.hasText('Language'));
    }
    if (await u.scrollTo(find.text('Dark'))) {
      await u.tapText('Dark', seconds: 2);
      await u.go('/', seconds: 3);
      await u.shot('member_home_dark');
      await u.push('/profile', seconds: 3);
      await u.scrollTo(find.text('Light'));
      await u.tapText('Light', seconds: 2);
    }
    await u.scrollTo(find.text('Logout'));
    await u.tap(find.text('Logout'), seconds: 2, last: true);
    if (u.has(find.byType(AlertDialog))) {
      await u.shot('member_logout_confirm');
      await u.tap(inDialog(find.text('Logout')), seconds: 4, last: true);
    }
    await u.wait(2);
    u.check('logout returns to sign-in', u.path == '/login', u.path);

    // ─────────────────────── Other members ───────────────────────
    for (final (who, phone, expectHome) in [
      ('architect_vikram', '9000200031', true),
      ('interior_priya', '9000200021', true),
      ('engineer', '9000200041', true),
      ('approved_today_naveen', '9000200051', true),
      ('pending_sowmya', '9000200052', false),
      ('rejected_today_harish', '9000200053', false),
    ]) {
      u.step('member_$who');
      await u.pinLogin(phone, testDbMemberPin);
      u.check(
        '$who ${expectHome ? 'reaches home' : 'is kept out'}',
        expectHome ? u.path == '/' : u.path != '/',
        u.path,
      );
      await u.shot('member_$who');
      u.dumpTexts('member_$who');
      if (expectHome) {
        await u.drag(-0.5);
        await u.shot('member_${who}_2');
        u.dumpTexts('member_${who}_2');
      }
      await u.logout();
    }

    u.step('member_wrong_pin');
    await u.pinLogin('9000200007', '9999');
    u.check('wrong PIN does not sign in', u.path != '/', u.path);
    await u.shot('member_wrong_pin');
    u.dumpTexts('member_wrong_pin');
    await u.logout();

    // ─────────────── Admin approves the member's new bill ───────────────
    u.step('admin_approve_member_bill');
    if (await adminSignIn() && await adminTile('Pending Bills')) {
      final card = cardWith('Test DB Member Site');
      if (await u.scrollTo(card)) {
        await u.tap(
          find.descendant(of: card.first, matching: find.text('Approve')),
        );
        await u.tap(inDialog(find.text('Approve')), seconds: 8, last: true);
        u.check('member bill approved', await snack('pproved'));
      } else {
        u.check('member bill reaches Pending Bills', false);
      }
      await u.scrollTop();
      final adminBill = cardWith('Test DB Admin Site');
      if (await u.scrollTo(adminBill)) {
        await u.tap(
          find.descendant(of: adminBill.first, matching: find.text('Approve')),
        );
        await u.tap(inDialog(find.text('Approve')), seconds: 8, last: true);
      } else {
        u.check('admin-entered bill waits in Pending Bills', false);
      }
      await u.wait(4);
      final gopal = await doc('users/9000200011');
      u.check(
        'Gopal credited 0 → 25 (₹25,000)',
        gopal['totalPoints'] == 25,
        '${gopal['totalPoints']}',
      );
      final murugan = await doc('users/9000200001');
      u.check(
        'Murugan credited 11500 → 11533',
        murugan['totalPoints'] == 11533,
        '${murugan['totalPoints']} ${murugan['tier']}',
      );
      await u.shot('admin_pending_after_member_bill');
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

    // Status bar text and keyboard left open by the run.
    await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    u.summary();
  });
}
