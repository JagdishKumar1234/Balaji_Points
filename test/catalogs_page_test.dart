import 'dart:math' as math;

import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/screens/common/catalog/catalog_widgets.dart';
import 'package:balaji_points/presentation/screens/common/catalog/catalogs_page.dart';
import 'package:balaji_points/services/platform/catalog_service.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Catalogs: category names first (navy cards or a list, all on one
/// screen); a category opens its catalogs; a cover opens the reader.
void main() {
  // The app's font (bundled Nunito), so names are measured as on a phone.
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    const files = {
      FontWeight.w400: 'Regular',
      FontWeight.w500: 'Medium',
      FontWeight.w600: 'SemiBold',
      FontWeight.w700: 'Bold',
      FontWeight.w800: 'ExtraBold',
      FontWeight.w900: 'Black',
    };
    for (final MapEntry(key: weight, value: file) in files.entries) {
      final family = GoogleFonts.nunito(fontWeight: weight).fontFamily!;
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/google_fonts/Nunito-$file.ttf')))
          .load();
    }
  });

  late FakeFirebaseFirestore db;
  late List<String> opened;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
    opened = [];
    for (final c in [
      {'id': 'laminates', 'name': 'Laminates', 'sortOrder': 1, 'n': 2},
      {'id': 'doors', 'name': 'Doors', 'sortOrder': 2, 'n': 1},
      // No catalogs yet: no card.
      {'id': 'hinges', 'name': 'Hinges', 'sortOrder': 3, 'n': 0},
    ]) {
      await db.collection('catalog_categories').doc(c['id'] as String).set({
        'name': c['name'],
        'sortOrder': c['sortOrder'],
        'catalogCount': c['n'],
      });
    }
    for (final c in [
      {'id': 'v', 'cat': 'laminates', 'title': 'Virgo ABCO', 'cover': ''},
      {
        'id': 'b',
        'cat': 'laminates',
        'title': 'Blinco',
        'cover': 'https://example.com/b.jpg',
      },
      {'id': 'k', 'cat': 'doors', 'title': 'Kan-B E3 Pro', 'cover': ''},
    ]) {
      await db.collection('catalogs').doc(c['id']).set({
        'categoryId': c['cat'],
        'title': c['title'],
        'pdfUrl': 'https://example.com/${c['id']}.pdf',
        'pages': 10,
        'coverUrl': c['cover'],
      });
    }
  });

  Future<void> pump(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/catalogs',
      routes: [
        GoRoute(
          path: '/catalogs',
          builder: (_, __) => const CatalogsPage(),
          routes: [
            GoRoute(
              path: ':categoryId',
              builder: (_, s) => CatalogCategoryPage(
                categoryId: s.pathParameters['categoryId']!,
              ),
              routes: [
                GoRoute(
                  path: ':catalogId',
                  builder: (_, s) {
                    opened.add(s.pathParameters['catalogId']!);
                    return const Scaffold(body: Text('reader'));
                  },
                ),
              ],
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          catalogServiceProvider.overrideWithValue(CatalogService(db)),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('first screen shows category names only, in order', (
    tester,
  ) async {
    await pump(tester);
    final laminates = find.byKey(const ValueKey('catalog-category-laminates'));
    final doors = find.byKey(const ValueKey('catalog-category-doors'));
    expect(laminates, findsOneWidget);
    expect(doors, findsOneWidget);
    expect(find.text('Laminates'), findsOneWidget);
    expect(find.text('2 categories'), findsOneWidget);
    expect(find.text('2 catalogs'), findsOneWidget);
    expect(find.text('1 catalog'), findsOneWidget);
    // No catalog covers or titles yet; a category with none has no card.
    expect(find.byType(CatalogCover), findsNothing);
    expect(find.text('Virgo ABCO'), findsNothing);
    expect(find.text('Hinges'), findsNothing);
    expect(
      tester.getTopLeft(laminates).dx < tester.getTopLeft(doors).dx,
      isTrue,
    );
  });

  testWidgets('the view switch shows a list and is remembered', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('catalog-view-toggle')));
    await settle(tester);
    final laminates = find.byKey(const ValueKey('catalog-category-laminates'));
    final doors = find.byKey(const ValueKey('catalog-category-doors'));
    // One column: Doors under Laminates, and the count as a number.
    expect(
      tester.getTopLeft(doors).dy > tester.getTopLeft(laminates).dy,
      isTrue,
    );
    expect(tester.getTopLeft(doors).dx, tester.getTopLeft(laminates).dx);
    expect(find.text('2 catalogs'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('catalog_category_view_v1'), 'list');
  });

  group('10 categories a screen, names shown whole', () {
    // Live category names (2026-12-24), longest first, plus a few more.
    const names = [
      'Mortice Lock & Rose Model Lock',
      'Pre Laminate Partical Board',
      'Action Tesa Boilo Board',
      'Pre Laminate Mdf Board',
      'Godrej Safety LOCKERS',
      'Bathroom Accessories',
      'Kitchen Accessories',
      'Action Tesa HDHMR',
      'Charcoal Louvers',
      'Cup Board Handle',
      'Ladder Aluminum',
      'Liner Catalog',
      'Digital Lock',
      'Hpl Catalog',
      'Pollymarbal',
      'Hardware',
      'Plywood',
      'Sliding Systems',
      'Wardrobe Fittings',
      'Glass Fittings',
    ];

    Future<void> seedMany() async {
      for (var i = 0; i < names.length; i++) {
        await db.collection('catalog_categories').doc('c$i').set({
          // Before the two from setUp, so the longest name is on screen.
          'name': names[i],
          'sortOrder': -100 + i,
          'catalogCount': 1,
        });
        // Two-digit counts too: the pill must show "15 catalogs" whole.
        for (var j = 0; j < (i.isEven ? 15 : 1); j++) {
          await db.collection('catalogs').doc('x${i}_$j').set({
            'categoryId': 'c$i',
            'title': 'Catalog $i $j',
            'pdfUrl': 'https://example.com/x${i}_$j.pdf',
          });
        }
      }
    }

    void screen(
      WidgetTester tester,
      Size dp, {
      double top = 0,
      double bottom = 0,
      double fontScale = 1,
    }) {
      const ratio = 3.0;
      tester.view.physicalSize = dp * ratio;
      tester.view.devicePixelRatio = ratio;
      tester.view.padding = FakeViewPadding(
        top: top * ratio,
        bottom: bottom * ratio,
      );
      tester.platformDispatcher.textScaleFactorTestValue = fontScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }

    List<Rect> visibleTiles(WidgetTester tester) {
      final viewport = tester.getRect(find.byType(CustomScrollView));
      final tiles = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('catalog-category-'),
      );
      return tiles
          .evaluate()
          .map((e) => tester.getRect(find.byWidget(e.widget)))
          .where(
            (r) =>
                r.top >= viewport.top - 0.5 &&
                r.bottom <= viewport.bottom + 0.5,
          )
          .toList();
    }

    void expectWholeNames(WidgetTester tester) {
      for (final name in names.take(8)) {
        final text = find.text(name);
        if (text.evaluate().isEmpty) continue;
        final paragraph = tester.renderObject<RenderParagraph>(text);
        expect(paragraph.didExceedMaxLines, isFalse, reason: name);
      }
      final counts = find.text('15 catalogs');
      expect(counts, findsWidgets);
      for (final e in counts.evaluate()) {
        final paragraph = e.renderObject! as RenderParagraph;
        expect(paragraph.didExceedMaxLines, isFalse, reason: '15 catalogs');
      }
    }

    for (final (label, size, top, bottom) in [
      ('iPhone 6.1"', const Size(390, 844), 47.0, 34.0),
      ('small Android', const Size(360, 740), 24.0, 24.0),
    ]) {
      testWidgets('$label, cards: 2 a row, 10 on screen', (tester) async {
        screen(tester, size, top: top, bottom: bottom);
        await seedMany();
        await pump(tester);
        expect(tester.takeException(), isNull);
        final tiles = visibleTiles(tester);
        expect(tiles.length, 10);
        expect(tiles.map((r) => r.left.round()).toSet().length, 2);
        expectWholeNames(tester);
      });

      testWidgets('$label, list: full width, 10 on screen', (tester) async {
        SharedPreferences.setMockInitialValues({
          'catalog_category_view_v1': 'list',
        });
        screen(tester, size, top: top, bottom: bottom);
        await seedMany();
        await pump(tester);
        expect(tester.takeException(), isNull);
        final tiles = visibleTiles(tester);
        expect(tiles.length, 10);
        for (final r in tiles) {
          expect(r.width, size.width - 32);
        }
        expectWholeNames(tester);
      });
    }

    testWidgets('web: still 2 cards a row, centred', (tester) async {
      screen(tester, const Size(1440, 900));
      await seedMany();
      await pump(tester);
      final tiles = visibleTiles(tester);
      expect(tiles.map((r) => r.left.round()).toSet().length, 2);
      final left = tiles.map((r) => r.left).reduce(math.min);
      final right = tiles.map((r) => r.right).reduce(math.max);
      expect(right - left, lessThanOrEqualTo(760));
      expect((left - (1440 - right)).abs() < 1, isTrue);
    });

    testWidgets('large phone font: nothing overflows or is cut off', (
      tester,
    ) async {
      screen(tester, const Size(390, 844), top: 47, bottom: 34, fontScale: 1.3);
      await seedMany();
      await pump(tester);
      expect(tester.takeException(), isNull);
      expectWholeNames(tester);
      await tester.tap(find.byKey(const ValueKey('catalog-view-toggle')));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expectWholeNames(tester);
    });
  });

  test('tile height: 10 a screen, never below what the text needs', () {
    double extent(double height, {double min = 44}) => categoryTileExtent(
      height: height,
      rows: 10,
      gap: 8,
      minExtent: min,
      maxExtent: 76,
    );
    expect(extent(672), 60);
    expect(extent(2000), 76);
    expect(extent(300), 44);
    // Very large phone font: the text's need wins over the maximum.
    expect(extent(672, min: 90), 90);
  });

  testWidgets('a card opens every catalog of that category', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('catalog-category-laminates')));
    await tester.pumpAndSettle();
    // Title of the category screen.
    expect(find.text('Laminates'), findsOneWidget);
    expect(find.text('Virgo ABCO'), findsOneWidget);
    expect(find.text('Blinco'), findsOneWidget);
    expect(find.text('Kan-B E3 Pro'), findsNothing);
  });

  testWidgets('a cover in a category opens the reader', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('catalog-category-doors')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kan-B E3 Pro'));
    await tester.pumpAndSettle();
    expect(opened, ['k']);
    expect(find.text('reader'), findsOneWidget);
  });

  testWidgets('tiles do not overflow with large system fonts', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('catalog-category-laminates')));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Virgo ABCO'), findsOneWidget);
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
