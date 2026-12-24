// Shared helpers for the Test DB app tests (integration_test/testdb_*):
// drive the real app on an iOS simulator against the LIVE project, in the
// "Test DB - for testing" branch only.
//
// Output lines (read by tool/testdb_ui.sh):
//   TESTDB_SHOT:<name>        save the simulator screen now
//   TESTDB_CHECK:PASS|FAIL:<section>:<name>[ · detail]
//   TESTDB_TEXTS:<name>:<json list of visible texts>
//   TESTDB_UIERROR:<section>:<first line of a Flutter error>
//   TESTDB_STEP:<section>
import 'dart:convert';
import 'dart:io';

import 'package:balaji_points/config/routes.dart';
import 'package:balaji_points/providers/auth_provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// The only branch these tests may change.
const testDbBranchId = 'JBrsumRy5j6MSB0Jlu3w';
// The Test DB admin's sign-in comes from integration_test/testdb/
// testdb_login.json (git-ignored; copy testdb_login.example.json), which
// tool/testdb_ui.sh passes with --dart-define-from-file. Never commit it.
const testDbAdminEmail = String.fromEnvironment('TESTDB_ADMIN_EMAIL');
const testDbAdminPassword = String.fromEnvironment('TESTDB_ADMIN_PASSWORD');
const testDbMemberPin = '1234';

/// Required on the command line, so the live tests never run by accident.
const testDbLive = bool.fromEnvironment('TESTDB_LIVE');

class TestDbUi {
  TestDbUi(this.tester);
  final WidgetTester tester;

  String section = 'start';
  final results = <String>[];
  final uiErrors = <String>[];
  int _shot = 0;

  void log(String s) {
    // ignore: avoid_print
    print(s);
  }

  void step(String name) {
    section = name;
    log('TESTDB_STEP:$name');
  }

  /// Records Flutter errors (overflows, exceptions in build) as findings
  /// instead of stopping the run.
  void catchUiErrors() {
    FlutterError.onError = (details) {
      final first = details.exceptionAsString().split('\n').first;
      // Where it comes from: "The relevant error-causing widget was: X
      // file:///…/lib/…dart:L:C".
      final full = details.toString().split('\n');
      final at = full.indexWhere((l) => l.contains('error-causing widget'));
      var where = '';
      if (at >= 0) {
        where = full
            .skip(at)
            .take(3)
            .join(' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .replaceAll(RegExp(r'file:///\S*/lib/'), 'lib/');
      }
      final line = where.isEmpty
          ? '$section: $first'
          : '$section: $first @ $where';
      if (!uiErrors.contains(line)) {
        uiErrors.add(line);
        log('TESTDB_UIERROR:$line');
      }
    };
  }

  void check(String name, bool ok, [String detail = '']) {
    final tail = detail.isEmpty ? '' : ' · $detail';
    results.add('${ok ? 'PASS' : 'FAIL'}|$section|$name$tail');
    log('TESTDB_CHECK:${ok ? 'PASS' : 'FAIL'}:$section:$name$tail');
  }

  /// Holds the screen still while tool/testdb_ui.sh saves it.
  Future<void> shot(String name) async {
    await wait(1.2);
    _shot++;
    final file = '${_shot.toString().padLeft(3, '0')}_$name';
    log('TESTDB_SHOT:$file');
    await wait(2.5);
  }

  /// Every visible text on screen, in reading order (for the report).
  List<String> texts() {
    final out = <String>[];
    void add(String? s) {
      final t = (s ?? '').replaceAll('\n', ' ').trim();
      if (t.isNotEmpty && !out.contains(t)) out.add(t);
    }

    for (final e in find.byType(RichText).evaluate()) {
      final w = e.widget as RichText;
      add(w.text.toPlainText());
    }
    for (final e in find.byType(EditableText).evaluate()) {
      add((e.widget as EditableText).controller.text);
    }
    return out;
  }

  void dumpTexts(String name) {
    log('TESTDB_TEXTS:$name:${jsonEncode(texts())}');
  }

  Future<void> wait(num seconds) async {
    final end = DateTime.now().add(
      Duration(milliseconds: (seconds * 1000).round()),
    );
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  BuildContext? get ctx => navigatorKey.currentContext;

  String get path {
    final c = ctx;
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

  bool showsError() =>
      hasText('permission-denied') ||
      hasText('Error loading') ||
      hasText('Something went wrong') ||
      hasText('PERMISSION_DENIED') ||
      hasText('Exception');

  Future<bool> waitFor(Finder f, {num seconds = 8}) async {
    final end = DateTime.now().add(
      Duration(milliseconds: (seconds * 1000).round()),
    );
    while (DateTime.now().isBefore(end)) {
      if (has(f)) return true;
      await wait(0.25);
    }
    return has(f);
  }

  Future<void> go(String route, {num seconds = 3}) async {
    final c = ctx;
    if (c != null) GoRouter.of(c).go(route);
    await wait(seconds);
  }

  Future<void> push(String route, {num seconds = 3}) async {
    final c = ctx;
    if (c != null) GoRouter.of(c).push(route);
    await wait(seconds);
  }

  Future<void> back({num seconds = 2}) async {
    final c = ctx;
    if (c != null && GoRouter.of(c).canPop()) {
      GoRouter.of(c).pop();
    } else {
      await navigatorKey.currentState?.maybePop();
    }
    await wait(seconds);
  }

  /// Closes a dialog, sheet or full-screen route on top of the router.
  Future<void> popTop({num seconds = 1.5}) async {
    await navigatorKey.currentState?.maybePop();
    await wait(seconds);
  }

  Future<bool> tap(Finder f, {num seconds = 2, bool last = false}) async {
    if (!has(f)) {
      log('TESTDB_MISS:$section:${f.describeMatch(Plurality.zero)}');
      return false;
    }
    final many = f.evaluate().length > 1;
    final one = many ? (last ? f.last : f.first) : f;
    try {
      await tester.ensureVisible(one);
    } catch (_) {}
    await wait(0.4);
    await tester.tap(one, warnIfMissed: false);
    await wait(seconds);
    return true;
  }

  Future<bool> tapText(String text, {num seconds = 2, bool last = false}) =>
      tap(find.text(text), seconds: seconds, last: last);

  Future<void> enter(Finder field, String text) async {
    if (!has(field)) {
      log('TESTDB_MISS:$section:field for "$text"');
      return;
    }
    try {
      await tester.ensureVisible(field.first);
    } catch (_) {}
    await tester.tap(field.first, warnIfMissed: false);
    await wait(0.3);
    await tester.enterText(field.first, text);
    await wait(0.5);
  }

  /// The text field whose label, hint or nearby text contains [label].
  Finder field(String label) {
    final byDecoration = find.byWidgetPredicate((w) {
      if (w is! TextField) return false;
      final d = w.decoration;
      return (d?.labelText ?? '').contains(label) ||
          (d?.hintText ?? '').contains(label);
    });
    if (has(byDecoration)) return byDecoration;
    return find.descendant(
      of: find.ancestor(
        of: find.textContaining(label),
        matching: find.byType(Column),
      ),
      matching: find.byType(TextField),
    );
  }

  void unfocus() => FocusManager.instance.primaryFocus?.unfocus();

  /// Scrolls the screen's main list until [f] is visible.
  Future<bool> scrollTo(Finder f, {bool up = false, int tries = 14}) async {
    for (var i = 0; i < tries && !has(f); i++) {
      await drag(up ? 0.35 : -0.35);
    }
    if (has(f)) {
      try {
        await tester.ensureVisible(f.first);
      } catch (_) {}
      await wait(0.6);
      return true;
    }
    return false;
  }

  Future<void> drag(double fraction) async {
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.timedDragFrom(
      Offset(size.width / 2, size.height * 0.6),
      Offset(0, size.height * fraction),
      const Duration(milliseconds: 500),
    );
    await wait(0.6);
  }

  Future<void> scrollTop() async {
    for (var i = 0; i < 6; i++) {
      await drag(0.45);
    }
  }

  /// Email + password, the admin's way in.
  Future<void> emailLogin(String email, String password) async {
    if (email.isEmpty || password.isEmpty) {
      fail(
        'No Test DB admin sign-in: copy integration_test/testdb/'
        'testdb_login.example.json to testdb_login.json and fill it in.',
      );
    }
    await go('/login', seconds: 3);
    await enter(find.byType(TextField).at(0), email);
    await enter(find.byType(TextField).at(1), password);
    unfocus();
    await wait(0.5);
    await tap(find.text('Sign in'), seconds: 8, last: true);
  }

  /// Phone + PIN, the member's way in.
  Future<void> pinLogin(String phone, String pin) async {
    await go('/phone-pin-login', seconds: 2);
    await enter(find.byType(TextField).first, phone);
    unfocus();
    await wait(0.5);
    await tap(find.text('Continue to PIN'), seconds: 4, last: true);
    if (!path.startsWith('/pin-login')) {
      await go('/pin-login?phone=$phone', seconds: 2);
    }
    await enter(find.byType(TextField).first, pin);
    unfocus();
    await wait(0.5);
    await tap(find.text('Login'), seconds: 8, last: true);
  }

  Future<void> logout() async {
    final c = ctx;
    if (c != null) {
      await ProviderScope.containerOf(
        c,
        listen: false,
      ).read(authProvider.notifier).logout();
    }
    await wait(2);
    await go('/login', seconds: 3);
  }

  /// After a sign-in: this phone's push identity and what the user's record
  /// holds, as TESTDB_DEVICE:{json}. [userDocId] is the users/ document.
  /// Waits up to [waitSeconds] for the record to hold this phone's token
  /// (on iOS the token only exists once the APNs token has arrived).
  Future<Map<String, dynamic>> logDevice(
    String who,
    String userDocId, {
    num waitSeconds = 10,
  }) async {
    final messaging = FirebaseMessaging.instance;
    String? apns, fcm, err, saved;
    AuthorizationStatus? status;
    final start = DateTime.now();
    try {
      status = (await messaging.getNotificationSettings()).authorizationStatus;
    } catch (e) {
      err = '$e';
    }
    final end = start.add(Duration(milliseconds: (waitSeconds * 1000).round()));
    while (true) {
      try {
        apns ??= await messaging.getAPNSToken();
        if (apns != null || !Platform.isIOS) fcm ??= await messaging.getToken();
      } catch (e) {
        err = '$e';
      }
      final d = await FirebaseFirestore.instance.doc('users/$userDocId').get();
      saved = d.data()?['fcmToken'] as String?;
      if ((fcm != null && saved == fcm) || DateTime.now().isAfter(end)) break;
      await wait(1);
    }
    final matches = fcm != null && fcm == saved;
    final info = <String, dynamic>{
      'who': who,
      'user': userDocId,
      'os': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'host': Platform.localHostname,
      'permission': status?.name,
      'apnsToken': apns,
      'fcmToken': fcm,
      'savedToken': saved,
      'savedMatches': matches,
      'seconds': DateTime.now().difference(start).inMilliseconds / 1000,
      if (err != null && !matches) 'error': err,
    };
    log('TESTDB_DEVICE:${jsonEncode(info)}');
    return info;
  }

  /// Prints the summary the report is built from.
  void summary() {
    log(
      'TESTDB_SUMMARY:${results.where((r) => r.startsWith('PASS')).length}'
      ' passed, ${results.where((r) => r.startsWith('FAIL')).length} failed,'
      ' ${uiErrors.length} UI errors',
    );
    log('TESTDB_DONE');
  }
}

/// Keeps flutter_test's own error check quiet: the run reports UI errors
/// itself, and one overflow must not hide every other result.
void quietRenderErrors() {
  debugPrintRebuildDirtyWidgets = false;
  RenderErrorBox.backgroundColor = const Color(0xFFFFE0E0);
}

/// Keeps the iOS "Allow notifications?" prompt away: a test cannot answer
/// it and it covers every screenshot. Asking for permission becomes reading
/// the current setting; every other plugin call goes through unchanged.
void noNotificationPrompts() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const codec = StandardMethodCodec();

  Future<ByteData?> forward(String channel, ByteData? message) =>
      messenger.delegate.send(channel, message) ?? Future.value(null);

  const fcm = 'plugins.flutter.io/firebase_messaging';
  messenger.setMockMessageHandler(fcm, (message) {
    final call = codec.decodeMethodCall(message);
    if (call.method != 'Messaging#requestPermission') {
      return forward(fcm, message);
    }
    final args = Map<String, dynamic>.from(call.arguments as Map? ?? {});
    return forward(
      fcm,
      codec.encodeMethodCall(
        MethodCall('Messaging#getNotificationSettings', {
          'appName': args['appName'],
        }),
      ),
    );
  });

  const local = 'dexterous.com/flutter/local_notifications';
  messenger.setMockMessageHandler(local, (message) {
    final call = codec.decodeMethodCall(message);
    if (call.method != 'initialize' || call.arguments is! Map) {
      return forward(local, message);
    }
    final args = Map<String, dynamic>.from(call.arguments as Map);
    for (final k in [
      'requestAlertPermission',
      'requestSoundPermission',
      'requestBadgePermission',
    ]) {
      if (args.containsKey(k)) args[k] = false;
    }
    return forward(
      local,
      codec.encodeMethodCall(MethodCall('initialize', args)),
    );
  });
}
