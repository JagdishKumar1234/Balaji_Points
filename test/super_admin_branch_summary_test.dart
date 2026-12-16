import 'package:balaji_points/core/design/app_theme.dart';
import 'package:balaji_points/core/firebase/app_firestore.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/screens/super_admin/super_admin_branch_statistics_dialog.dart';
import 'package:balaji_points/presentation/screens/super_admin/super_admin_branches_tab.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets(
    'Statistics button has a visible label at phone and desktop widths',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final width in [320.0, 360.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 700);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppThemeData.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              appBar: AppBar(
                title: const Text('Super Admin'),
                actions: [
                  SuperAdminStatisticsButton(
                    compact: width < 420,
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(width < 420 ? 'Stats' : 'Statistics'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('shows role and platform counts by branch and total', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    for (final (id, name) in [
      ('erode', 'E Road'),
      ('karur', 'Karur'),
      ('pollachi', 'Pollachi'),
    ]) {
      await db.collection('branches').doc(id).set({
        'name': name,
        'shortName': name,
        'isActive': true,
      });
    }

    Future<void> user(
      String id,
      String branch, {
      String? role,
      String? platform,
      bool verified = true,
      bool active = true,
      String? status,
      String? migratedToUid,
    }) async {
      await db.collection('users').doc(id).set({
        'branchId': branch,
        if (role != null) 'role': role,
        if (platform != null) 'platform': platform,
        'profile_verified': verified,
        'active': active,
        if (status != null) 'status': status,
        if (migratedToUid != null) 'migratedToUid': migratedToUid,
      });
    }

    await user('e-carpenter', 'erode', role: 'carpenter', platform: 'iOS');
    await user('e-legacy-carpenter', 'erode', platform: 'android');
    await user(
      'e-designer',
      'erode',
      role: 'interior_designer',
      platform: 'iOS',
    );
    await user('e-engineer', 'erode', role: 'engineer', platform: 'android');
    await user('e-architect', 'erode', role: 'architect', platform: 'ios');
    await user('e-admin', 'erode', role: 'admin', platform: 'android');
    await user(
      'e-pending',
      'erode',
      role: 'carpenter',
      platform: 'android',
      verified: false,
    );
    await user(
      'e-deleted',
      'erode',
      role: 'carpenter',
      platform: 'ios',
      status: 'deleted',
    );
    await user(
      'e-legacy-duplicate',
      'erode',
      role: 'carpenter',
      platform: 'android',
      active: false,
    );
    await user(
      'e-migrated-duplicate',
      'erode',
      role: 'carpenter',
      platform: 'android',
      migratedToUid: 'canonical-user',
    );
    await user('k-carpenter', 'karur', role: 'carpenter', platform: 'android');
    await user(
      'k-designer',
      'karur',
      role: 'interior_designer',
      platform: 'iOS',
    );
    await user('k-admin', 'karur', role: 'admin', platform: 'android');
    await user('unassigned', 'unknown', role: 'carpenter', platform: 'ios');

    overrideAppFirestoreForTesting(db);
    addTearDown(() => overrideAppFirestoreForTesting(null));

    tester.view.physicalSize = const Size(360, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemeData.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(
              actions: [
                IconButton(
                  key: const ValueKey('super-admin-statistics'),
                  tooltip: 'Statistics',
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const SuperAdminBranchStatisticsDialog(),
                  ),
                  icon: const Icon(Icons.bar_chart_rounded),
                ),
              ],
            ),
            body: const SuperAdminBranchesTab(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DataTable), findsNothing);
    expect(find.byType(ListView), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('Pollachi').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('super-admin-statistics')));
    await tester.pumpAndSettle();

    final table = tester.widget<DataTable>(
      find.byKey(const ValueKey('super-admin-branch-user-summary')),
    );
    List<String?> values(DataRow row) =>
        row.cells.map((cell) => (cell.child as Text).data).toList();

    expect(table.rows, hasLength(4));
    expect(values(table.rows[0]), [
      'E Road',
      '2',
      '1',
      '1',
      '1',
      '1',
      '3',
      '3',
    ]);
    expect(values(table.rows[1]), ['Karur', '1', '1', '0', '0', '1', '1', '2']);
    expect(values(table.rows[2]), [
      'Pollachi',
      '0',
      '0',
      '0',
      '0',
      '0',
      '0',
      '0',
    ]);
    expect(values(table.rows[3]), ['Total', '3', '2', '1', '1', '2', '4', '5']);
    expect(tester.takeException(), isNull);
  });
}
