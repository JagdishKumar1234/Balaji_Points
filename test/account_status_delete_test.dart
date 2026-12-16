// Delete my account on the "Waiting for approval" / "Request sent" /
// rejected screen (App Store rule 5.1.1(v)): an account made in the app must
// be deletable in the app, even before the branch approves it.
import 'dart:io';

import 'package:balaji_points/core/design/app_theme.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/screens/common/auth/account_status_page.dart';
import 'package:balaji_points/services/auth/account_approval_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

const _deleteKey = ValueKey('account-status-delete');
const _gate = AccountGate(
  status: 'pending',
  branchName: 'E Road',
  branchPhone: '9000000000',
);

Future<void> _pump(
  WidgetTester tester,
  AccountGate gate, {
  bool justRegistered = false,
  Size size = const Size(375, 667), // iPhone SE: the smallest supported
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/account-status',
    routes: [
      GoRoute(path: '/login', builder: (_, __) => const Text('login-screen')),
      GoRoute(
        path: '/account-status',
        builder: (_, __) =>
            AccountStatusPage(gate: gate, justRegistered: justRegistered),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp.router(
        theme: AppThemeData.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('AccountGate.canDelete', () {
    test('not without a known sign-in (Google, saved session)', () {
      expect(_gate.canDelete, isFalse);
    });

    test('after an email sign-up or sign-in', () {
      final g = _gate.withSignIn(email: ' new@demo.local ');
      expect(g.canDelete, isTrue);
      expect(g.email, 'new@demo.local');
      expect(g.pinPhone, isEmpty);
      // Everything else is kept.
      expect(g.status, 'pending');
      expect(g.branchName, 'E Road');
      expect(g.branchPhone, '9000000000');
    });

    test('after a PIN sign-in', () {
      final g = _gate.withSignIn(pinPhone: '9000000101');
      expect(g.canDelete, isTrue);
      expect(g.pinPhone, '9000000101');
    });
  });

  testWidgets('no Delete my account when we cannot ask who it is', (
    tester,
  ) async {
    await _pump(tester, _gate);
    expect(find.byKey(_deleteKey), findsNothing);
    expect(find.text('Back to sign in'), findsOneWidget);
  });

  testWidgets('"Request sent" after email sign-up: delete asks the password', (
    tester,
  ) async {
    await _pump(
      tester,
      _gate.withSignIn(email: 'new@demo.local'),
      justRegistered: true,
    );
    expect(find.text('Request sent'), findsOneWidget);
    expect(find.byKey(_deleteKey), findsOneWidget);
    // Fits the smallest iPhone without overflowing.
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(_deleteKey));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('delete-account-dialog')), findsOneWidget);
    expect(
      find.textContaining('cancels your account request'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('delete-account-password')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('delete-account-pin')), findsNothing);

    // "Yes, delete" waits for the password.
    final yes = find.byKey(const ValueKey('delete-account-yes'));
    bool yesEnabled() =>
        tester.widget<ButtonStyleButton>(
          find.descendant(of: yes, matching: find.bySubtype<ButtonStyleButton>()),
        ).onPressed !=
        null;
    expect(yesEnabled(), isFalse);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('delete-account-password')),
        matching: find.byType(EditableText),
      ),
      'Secret 1',
    );
    await tester.pump();
    expect(yesEnabled(), isTrue);

    // No closes it and keeps the account.
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('delete-account-dialog')), findsNothing);
    expect(find.text('Request sent'), findsOneWidget);
  });

  testWidgets('waiting after a PIN sign-in: delete asks the PIN', (
    tester,
  ) async {
    await _pump(tester, _gate.withSignIn(pinPhone: '9000000101'));
    expect(find.text('Waiting for approval'), findsOneWidget);
    await tester.tap(find.byKey(_deleteKey));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('delete-account-pin')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('delete-account-password')),
      findsNothing,
    );
  });

  testWidgets('rejected account: delete uses the normal warning', (
    tester,
  ) async {
    const rejected = AccountGate(status: 'rejected', branchName: 'E Road');
    await _pump(tester, rejected.withSignIn(email: 'new@demo.local'));
    await tester.tap(find.byKey(_deleteKey));
    await tester.pumpAndSettle();
    expect(find.textContaining('permanently deletes your'), findsOneWidget);
    expect(find.textContaining('cancels your account request'), findsNothing);
  });

  test('sign-in paths tell the waiting screen how the person signed in', () {
    final src = File('lib/providers/auth_provider.dart').readAsStringSync();
    // Email sign-in, email sign-up and PIN sign-in.
    expect(src, contains("gate.withSignIn(email: firebaseUser.email ?? '')"));
    expect(src, contains('email: registeredUser.email ?? email.trim()'));
    expect(src, contains('pinPhone: AccountApprovalService.normalizePhone('));
  });
}
