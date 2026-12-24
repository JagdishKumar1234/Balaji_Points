import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:balaji_points/core/design/app_colors.dart';
import 'package:balaji_points/core/design/app_radius.dart';
import 'package:balaji_points/core/design/app_typography.dart';
import 'package:balaji_points/core/models/catalog.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/screens/common/catalog/catalog_widgets.dart';
import 'package:balaji_points/presentation/widgets/shared/app_loader.dart';
import 'package:balaji_points/presentation/widgets/shared/empty_state.dart';
import 'package:balaji_points/services/platform/catalog_service.dart';

/// The categories that have catalogs, in their set order, each with its
/// catalogs. Catalogs are the same in every branch.
List<(CatalogCategory, List<Catalog>)> catalogsByCategory(
  List<CatalogCategory> categories,
  List<Catalog> catalogs,
) => [
  for (final c in categories)
    (c, catalogs.where((x) => x.categoryId == c.id).toList()),
]..removeWhere((e) => e.$2.isEmpty);

/// How the categories screen lists categories.
enum CatalogCategoryView { cards, list }

/// The categories screen's view (cards or list), remembered on the phone.
final catalogCategoryViewProvider =
    NotifierProvider<CatalogCategoryViewNotifier, CatalogCategoryView>(
      CatalogCategoryViewNotifier.new,
    );

class CatalogCategoryViewNotifier extends Notifier<CatalogCategoryView> {
  static const _key = 'catalog_category_view_v1';

  @override
  CatalogCategoryView build() {
    _load();
    return CatalogCategoryView.cards;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_key) == CatalogCategoryView.list.name) {
        state = CatalogCategoryView.list;
      }
    } catch (_) {
      // No saved choice: cards.
    }
  }

  Future<void> toggle() async {
    state = state == CatalogCategoryView.cards
        ? CatalogCategoryView.list
        : CatalogCategoryView.cards;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, state.name);
    } catch (_) {
      // Kept for this session only.
    }
  }
}

/// Height of each category tile so [rows] rows fill [height] (10
/// categories a screen), between [minExtent] and [maxExtent]. When the
/// phone's font is so large that [minExtent] is the bigger one, it wins.
double categoryTileExtent({
  required double height,
  required int rows,
  required double gap,
  required double minExtent,
  required double maxExtent,
}) {
  final fit = (height - gap * (rows - 1)) / rows;
  return math.max(minExtent, math.min(maxExtent, fit));
}

/// Catalogs, first screen: category names only (Laminates, Doors...), as
/// navy cards or a list, all on one screen. A category opens its catalogs
/// ([CatalogCategoryPage]).
class CatalogsPage extends ConsumerWidget {
  const CatalogsPage({super.key, this.inTab = false});

  /// Shown as a tab (guest mode): no back arrow.
  final bool inTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final categoriesAsync = ref.watch(catalogCategoriesProvider);
    final catalogsAsync = ref.watch(allCatalogsProvider);
    final view = ref.watch(catalogCategoryViewProvider);
    final categories = categoriesAsync.asData?.value;
    final catalogs = catalogsAsync.asData?.value;
    final groups = categories != null && catalogs != null
        ? catalogsByCategory(categories, catalogs)
        : null;

    Widget body;
    if (groups != null) {
      body = _CategoryGrid(groups: groups, view: view);
    } else if (categoriesAsync.hasError || catalogsAsync.hasError) {
      body = CatalogLoadError(
        onRetry: () {
          ref.invalidate(catalogCategoriesProvider);
          ref.invalidate(allCatalogsProvider);
        },
      );
    } else {
      body = const Center(child: AppLoader());
    }

    final toList = view == CatalogCategoryView.cards;
    return Scaffold(
      backgroundColor: context.themeBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CatalogNavBar(
            showBack: !inTab,
            title: l10n.catalogs,
            subtitle: groups == null
                ? l10n.catalogsSubtitle
                : l10n.catalogCategoryCount(groups.length),
            actions: [
              IconButton(
                key: const ValueKey('catalog-view-toggle'),
                tooltip: toList ? l10n.catalogViewList : l10n.catalogViewCards,
                icon: Icon(
                  toList ? Icons.view_agenda_rounded : Icons.grid_view_rounded,
                ),
                onPressed: () =>
                    ref.read(catalogCategoryViewProvider.notifier).toggle(),
              ),
            ],
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _CategoryGrid extends ConsumerWidget {
  const _CategoryGrid({required this.groups, required this.view});

  final List<(CatalogCategory, List<Catalog>)> groups;
  final CatalogCategoryView view;

  static const double _top = 12;

  /// On a tablet or the web the two columns (or the list) stay this wide,
  /// centred.
  static const double _maxContentWidth = 760;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (groups.isEmpty) return const _NoCatalogs();
    final cards = view == CatalogCategoryView.cards;
    final scaler = MediaQuery.textScalerOf(context);
    final bottom = 16 + MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(
      builder: (context, box) {
        final gap = cards ? 12.0 : 8.0;
        final side = math.max(16.0, (box.maxWidth - _maxContentWidth) / 2);
        // 10 a screen: 5 rows of 2 cards, or 10 list rows. Never shorter
        // than two lines of the name at the phone's font size.
        final extent = categoryTileExtent(
          height: box.maxHeight - _top - bottom,
          rows: cards ? 5 : 10,
          gap: gap,
          minExtent: cards
              ? _CategoryCard.minHeight(scaler)
              : _CategoryRow.minHeight(scaler),
          maxExtent: cards ? 150 : 76,
        );
        return RefreshIndicator(
          onRefresh: () => Future.wait([
            ref.read(catalogCategoriesProvider.notifier).refresh(),
            ref.read(allCatalogsProvider.notifier).refresh(),
          ]),
          color: context.themePrimary,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, _top, side, bottom),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    // Cards: 2 a row on phones and the web. List: one
                    // full-width row each.
                    crossAxisCount: cards ? 2 : 1,
                    crossAxisSpacing: gap,
                    mainAxisSpacing: gap,
                    mainAxisExtent: extent,
                  ),
                  itemCount: groups.length,
                  itemBuilder: (context, i) {
                    final (category, list) = groups[i];
                    void open() => context.push('/catalogs/${category.id}');
                    return cards
                        ? _CategoryCard(
                            key: ValueKey('catalog-category-${category.id}'),
                            name: category.name,
                            count: list.length,
                            onTap: open,
                          )
                        : _CategoryRow(
                            key: ValueKey('catalog-category-${category.id}'),
                            name: category.name,
                            count: list.length,
                            onTap: open,
                          );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The category's first letter, used as its badge.
String _initial(String name) {
  final t = name.trim();
  return t.isEmpty ? '?' : t.characters.first.toUpperCase();
}

/// A category as a navy card: a gold letter badge and the catalog count on
/// top, and the name below in large white type. The name has its own space,
/// so nothing is drawn over it.
class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    super.key,
    required this.name,
    required this.count,
    required this.onTap,
  });

  final String name;
  final int count;
  final VoidCallback onTap;

  static const double _pad = 14;
  static const double _badge = 34;

  /// Padding, the badge row and two lines of the name at the smallest size.
  static double minHeight(TextScaler scaler) =>
      _pad * 2 + _badge + 10 + _FitText.lineHeight(scaler, 14) * 2;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const radius = BorderRadius.all(Radius.circular(16));
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.primaryLight, AppColors.primary],
          ),
          border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.22),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(_pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: _badge,
                      height: _badge,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: AppColors.gold,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        _initial(name),
                        textScaler: TextScaler.noScaling,
                        style: AppTypography.h5(
                          color: AppColors.primary,
                        ).copyWith(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                    ),
                    // All the free width goes to the count, right-aligned
                    // (a Spacer here would take half of it and cut
                    // "15 catalogs" short).
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: AppRadius.pill,
                            border: Border.all(
                              color: AppColors.gold.withValues(alpha: 0.6),
                            ),
                          ),
                          child: Text(
                            l10n.catalogCount(count),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption(color: AppColors.gold)
                                .copyWith(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: _FitText(
                    name,
                    maxSize: 18,
                    // Only a long name on a large phone font goes this small.
                    minSize: 12,
                    alignment: Alignment.bottomLeft,
                    style: AppTypography.h5(
                      color: AppColors.white,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A category as a full-width list row: a navy letter badge, the name, the
/// catalog count and an arrow.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    super.key,
    required this.name,
    required this.count,
    required this.onTap,
  });

  final String name;
  final int count;
  final VoidCallback onTap;

  static const double _vPad = 7;

  /// Padding and two lines of the name at the smallest size.
  static double minHeight(TextScaler scaler) =>
      _vPad * 2 + _FitText.lineHeight(scaler, 13) * 2 + 2;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const radius = BorderRadius.all(Radius.circular(14));
    return Material(
      color: context.themeCard,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: context.themeBorder),
          ),
          child: Row(
            children: [
              Container(width: 5, color: AppColors.gold),
              const SizedBox(width: 12),
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.all(Radius.circular(10)),
                ),
                child: Text(
                  _initial(name),
                  textScaler: TextScaler.noScaling,
                  style: AppTypography.h5(
                    color: AppColors.gold,
                  ).copyWith(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: _vPad),
                  child: _FitText(
                    name,
                    maxSize: 16.5,
                    minSize: 12,
                    style: AppTypography.h5(
                      color: context.themeTextPrimary,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: context.themeGoldSoft,
                  borderRadius: AppRadius.pill,
                ),
                child: Text(
                  l10n.catalogCount(count),
                  maxLines: 1,
                  style: AppTypography.caption(
                    color: context.themePendingText,
                  ).copyWith(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 2, right: 8),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: context.themeTextMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// [text] at the largest size from [maxSize] down to [minSize] that fits
/// the space it is given (as many lines as fit), so a long category name is
/// shown whole instead of being cut off or drawn over something else.
class _FitText extends StatelessWidget {
  const _FitText(
    this.text, {
    required this.style,
    required this.maxSize,
    required this.minSize,
    this.alignment = Alignment.centerLeft,
  });

  final String text;
  final TextStyle style;
  final double maxSize;
  final double minSize;
  final Alignment alignment;

  static const double _lineHeight = 1.18;

  /// One line of text at [size] with the phone's font scaling.
  static double lineHeight(TextScaler scaler, double size) =>
      scaler.scale(size) * _lineHeight;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    // Measured in exactly the style the Text below is drawn in.
    final base = DefaultTextStyle.of(context).style.merge(style);
    return LayoutBuilder(
      builder: (context, box) {
        var size = maxSize;
        var lines = 2;
        while (true) {
          if (box.maxHeight.isFinite) {
            lines = math.max(
              1,
              (box.maxHeight / lineHeight(scaler, size)).floor(),
            );
          }
          final painter = TextPainter(
            text: TextSpan(
              text: text,
              style: base.copyWith(fontSize: size, height: _lineHeight),
            ),
            textDirection: direction,
            textScaler: scaler,
            maxLines: lines,
          )..layout(maxWidth: box.maxWidth);
          final fits = !painter.didExceedMaxLines;
          painter.dispose();
          if (fits || size <= minSize) break;
          size -= 0.5;
        }
        return Align(
          alignment: alignment,
          child: Text(
            text,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(fontSize: size, height: _lineHeight),
          ),
        );
      },
    );
  }
}

/// Catalogs, second screen: every catalog in one category. A cover opens
/// the reader directly.
class CatalogCategoryPage extends ConsumerWidget {
  const CatalogCategoryPage({super.key, required this.categoryId});

  final String categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final categoriesAsync = ref.watch(catalogCategoriesProvider);
    final catalogsAsync = ref.watch(allCatalogsProvider);
    final categories = categoriesAsync.asData?.value;
    final catalogs = catalogsAsync.asData?.value;
    CatalogCategory? category;
    for (final c in categories ?? const <CatalogCategory>[]) {
      if (c.id == categoryId) category = c;
    }
    final list = catalogs
        ?.where((c) => c.categoryId == categoryId)
        .toList(growable: false);

    Widget body;
    if (categories != null && list != null) {
      body = list.isEmpty
          ? const _NoCatalogs()
          : CatalogGridScroll(
              onRefresh: () => ref.read(allCatalogsProvider.notifier).refresh(),
              itemCount: list.length,
              itemBuilder: (context, i) {
                final catalog = list[i];
                return CatalogGridTile(
                  key: ValueKey('catalog-${catalog.id}'),
                  coverUrl: catalog.coverUrl,
                  title: catalog.title,
                  meta: catalogMeta(l10n, catalog),
                  onTap: () =>
                      context.push('/catalogs/$categoryId/${catalog.id}'),
                );
              },
            );
    } else if (categoriesAsync.hasError || catalogsAsync.hasError) {
      body = CatalogLoadError(
        onRetry: () {
          ref.invalidate(catalogCategoriesProvider);
          ref.invalidate(allCatalogsProvider);
        },
      );
    } else {
      body = const Center(child: AppLoader());
    }

    return Scaffold(
      backgroundColor: context.themeBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CatalogNavBar(
            title: category?.name ?? l10n.catalogs,
            subtitle: list == null ? null : l10n.catalogCount(list.length),
            fallback: '/catalogs',
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// A pull-to-refresh grid of [CatalogGridTile]s.
class CatalogGridScroll extends StatelessWidget {
  const CatalogGridScroll({
    super.key,
    required this.onRefresh,
    required this.itemCount,
    required this.itemBuilder,
  });

  final Future<void> Function() onRefresh;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    if (itemCount == 0) return const _NoCatalogs();
    return LayoutBuilder(
      builder: (context, box) => RefreshIndicator(
        onRefresh: onRefresh,
        color: context.themePrimary,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                kCatalogGridPad,
                14,
                kCatalogGridPad,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              sliver: SliverGrid.builder(
                gridDelegate: catalogGridDelegate(context, box.maxWidth),
                itemCount: itemCount,
                itemBuilder: itemBuilder,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoCatalogs extends StatelessWidget {
  const _NoCatalogs();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 48),
        EmptyState(
          icon: Icons.menu_book_rounded,
          title: l10n.catalogsEmpty,
          message: l10n.catalogsEmptyMessage,
        ),
      ],
    );
  }
}

/// "Couldn't load catalogs" with a Retry button.
class CatalogLoadError extends StatelessWidget {
  const CatalogLoadError({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: EmptyState(
          icon: Icons.wifi_off_rounded,
          title: l10n.catalogLoadError,
          actionLabel: l10n.retry,
          onAction: onRetry,
        ),
      ),
    );
  }
}
