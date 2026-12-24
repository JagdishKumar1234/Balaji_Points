import 'package:balaji_points/core/firebase/app_firestore.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/widgets/admin/offers_management.dart';
import 'package:balaji_points/presentation/widgets/admin/spin_rules.dart';
import 'package:balaji_points/services/spin/daily_spin_service.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every branch shows the same offers (only the super admin changes them);
/// each branch admin sets their own branch's spin rules.
void main() {
  Widget app(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  Future<FakeFirebaseFirestore> seedOffers() async {
    final db = FakeFirebaseFirestore();
    await db.doc('offers/a').set({
      'title': 'Honda Activa (Gold)',
      'description': 'Gold reward',
      'points': 12000,
      'isActive': true,
      'sortOrder': 1,
    });
    await db.doc('offers/b').set({
      'title': 'Tata Aeris',
      'description': 'Car reward',
      'points': 65000,
      'isActive': true,
      'sortOrder': 2,
    });
    // Left by an older app version: never shown anywhere.
    await db.doc('offers/old').set({
      'title': 'Karur only',
      'description': '',
      'points': 1,
      'isActive': true,
      'branchId': 'karur',
    });
    return db;
  }

  testWidgets('a branch admin sees the shared offers read-only', (
    tester,
  ) async {
    overrideAppFirestoreForTesting(await seedOffers());
    addTearDown(() => overrideAppFirestoreForTesting(null));
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(const OffersManagement()));
    await tester.pumpAndSettle();

    expect(find.text('Honda Activa (Gold)'), findsOneWidget);
    expect(find.text('Tata Aeris'), findsOneWidget);
    expect(find.text('Karur only'), findsNothing);
    expect(find.byKey(const ValueKey('offers-shared-note')), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byIcon(Icons.edit_rounded), findsNothing);
    expect(find.byIcon(Icons.delete_rounded), findsNothing);
    expect(find.byIcon(Icons.swap_vert_rounded), findsNothing);
  });

  testWidgets('the super admin can add, edit, delete and arrange them', (
    tester,
  ) async {
    overrideAppFirestoreForTesting(await seedOffers());
    addTearDown(() => overrideAppFirestoreForTesting(null));
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(const OffersManagement(canEdit: true)));
    await tester.pumpAndSettle();

    expect(find.text('Karur only'), findsNothing);
    expect(find.byKey(const ValueKey('offers-shared-note')), findsNothing);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.byIcon(Icons.edit_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.delete_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.swap_vert_rounded), findsOneWidget);
  });

  testWidgets('a branch admin sees and edits their own branch rules', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    await db.doc('spin_settings/erode_main').set({
      'spinTime': '20:00',
      'trade': {'enabled': true, 'mode': 'automatic', 'minEligible': 4},
      'professional': {'enabled': false, 'mode': 'manual', 'minEligible': 3},
    });
    final service = DailySpinService(firestore: db);
    DailySpinSettings? edited;
    await tester.pumpWidget(
      app(
        BranchSpinRulesCard(
          rules: service.settings(branchId: 'erode_main'),
          onEdit: (s) => edited = s,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Rules for your branch only. Every branch starts with a minimum '
        'of 3.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Automatic draw time: 8:00 PM IST', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.text(
        'Carpenter & Interior: Automatic · minimum 4',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(
      find.text('Architect & Engineer: Off', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('admin-spin-settings')));
    expect(edited?.trade.minEligible, 4);
  });

  testWidgets('a branch with no rules of its own shows minimum 3', (
    tester,
  ) async {
    final service = DailySpinService(firestore: FakeFirebaseFirestore());
    await tester.pumpWidget(
      app(
        BranchSpinRulesCard(
          rules: service.settings(branchId: 'karur'),
          onEdit: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Automatic draw time: 9:30 PM IST', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.text(
        'Carpenter & Interior: Automatic · minimum 3',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Architect & Engineer: Admin manual · minimum 3',
        findRichText: true,
      ),
      findsOneWidget,
    );
  });

  test('draw time label', () {
    expect(spinTimeLabel('21:30'), '9:30 PM IST');
    expect(spinTimeLabel('00:05'), '12:05 AM IST');
    expect(spinTimeLabel('12:00'), '12:00 PM IST');
    expect(spinTimeLabel('09:45'), '9:45 AM IST');
  });
}
