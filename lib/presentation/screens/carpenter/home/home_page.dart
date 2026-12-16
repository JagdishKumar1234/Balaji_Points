import 'package:balaji_points/services/platform/catalog_service.dart';
import 'package:balaji_points/services/platform/catalog_file_cache.dart';
import 'package:balaji_points/core/models/catalog.dart';
import 'package:balaji_points/presentation/screens/common/catalog/catalog_widgets.dart';
import 'package:balaji_points/services/branch/current_branch_service.dart';
import 'package:balaji_points/services/telemetry/telemetry.dart';
import 'package:balaji_points/core/constants/app_constants.dart';
import 'package:balaji_points/core/design/app_radius.dart';
import 'dart:async';
import 'dart:math';

import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:balaji_points/core/design/app_colors.dart';
import 'package:balaji_points/core/design/app_spacing.dart';
import 'package:balaji_points/core/design/app_typography.dart';
import 'package:balaji_points/core/layout/carpenter_shell_layout.dart';
import 'package:balaji_points/core/layout/responsive.dart';
import 'package:balaji_points/core/logger.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/providers/home_provider.dart';
import 'package:balaji_points/providers/wallet_provider.dart';
import 'package:balaji_points/providers/loading_provider.dart';
import 'package:balaji_points/providers/branch_celebration_provider.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/widgets/diwali_celebration_dialog.dart';
import 'package:balaji_points/services/branch/branch_celebration_service.dart';
import 'package:balaji_points/services/user/user_points_sync_service.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/rank_celebration.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/widgets/home_drawer.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/widgets/home_section_title.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/widgets/home_feature_highlights.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/widgets/home_hero_card.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/widgets/home_greeting_banner.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/widgets/festival_greeting_card.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/widgets/home_top_carpenters.dart';
import 'package:balaji_points/presentation/widgets/carpenter/carpenter_top_nav_bar.dart';
import 'package:balaji_points/presentation/widgets/carpenter/offers_carousel.dart';
import 'package:balaji_points/presentation/widgets/shared/app_button.dart';
import 'package:balaji_points/presentation/widgets/shared/app_text.dart';
import 'package:balaji_points/presentation/widgets/shared/shimmer_loading.dart';
import 'package:balaji_points/presentation/widgets/shared/branch_banner.dart';
import 'package:balaji_points/services/notifications/fcm_service.dart';
import 'package:balaji_points/services/auth/session_service.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin<HomePage> {
  String _appVersion = '';
  String? _confettiPlayedKey;
  String? _dismissedGreetingId;
  bool _celebrationShownThisEntry = false;
  late ConfettiController _confettiController;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _confettiController = ConfettiController(
      duration: const Duration(seconds: 3),
    );
    _loadAppVersion();
    _loadDismissedGreeting();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prefetchCatalogs());
  }

  /// Loads the catalog lists and category covers in the background, so the
  /// Catalogs button opens a ready screen.
  void _prefetchCatalogs() {
    if (!mounted) return;
    prefetchCatalogs(ref);
    // PDFs too, so a catalog opens instantly. Starts a few seconds after
    // Home so it never competes with Home's own data; one file at a time.
    CatalogFileCache.instance.init();
    Future.delayed(const Duration(seconds: 4), () {
      if (!mounted) return;
      ref.listenManual<AsyncValue<List<Catalog>>>(
        allCatalogsProvider,
        (_, next) => next.whenData(CatalogFileCache.instance.preload),
        fireImmediately: true,
      );
    });
    // Covers for the Catalogs grid, decoded at the grid's size.
    ref
        .read(allCatalogsProvider.future)
        .then((list) {
          if (!mounted) return;
          precacheCatalogCovers(
            context,
            list.map((c) => c.coverUrl),
            width: kCatalogGridDecodeWidth,
          );
        })
        .catchError((_) {});
  }

  Future<void> _loadDismissedGreeting() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final dismissed = prefs.getString('dismissedGreetingId');
      if (mounted && dismissed != null) {
        setState(() => _dismissedGreetingId = dismissed);
      }
    } catch (e) {
      AppLogger.debug('Failed to load dismissed greeting ID: $e');
    }
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(
        () => _appVersion = AppLocalizations.of(
          context,
        )!.version('${info.version}', '${info.buildNumber}'),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _appVersion = 'Version 1.0.0');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(homeProvider.notifier).refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _confettiController.dispose();
    super.dispose();
  }

  Future<void> _handleLogout(BuildContext context) =>
      memberLogout(context, ref);

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final homeState = ref.watch(homeProvider);
    final celebrationEnabled =
        ref.watch(branchCelebrationEnabledProvider).asData?.value ?? false;
    final carpenterPoints = ref.watch(carpenterPointsProvider);
    final pointsReady = carpenterPoints.loaded;
    final displayHomeState = pointsReady
        ? homeState.copyWith(
            points: carpenterPoints.totalPoints,
            userData: homeState.userData != null
                ? {...homeState.userData!, 'tier': carpenterPoints.tier}
                : homeState.userData,
          )
        : homeState;
    final showHeroLoading = homeState.loading || !pointsReady;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final mq = MediaQuery.of(context);
    final canvas = context.themeBackground;
    final bottomPadding = CarpenterShellLayout.bottomPaddingForScrollView(mq);
    final fg = isDark ? AppColors.white : context.themeTextPrimary;
    final bg = canvas; // transparent — same as scaffold background
    final l10n = AppLocalizations.of(context)!;

    final userRole = (homeState.userData?['role'] as String? ?? 'carpenter')
        .toLowerCase();
    final branchId = (homeState.userData?['branchId'] as String? ?? '').trim();
    final branchName =
        (homeState.userData?['branchName'] as String? ?? branchId).trim();
    final currentPath = GoRouterState.of(context).uri.path;
    if (!homeState.loading &&
        currentPath == '/' &&
        AppConstants.isMemberRole(userRole) &&
        celebrationEnabled &&
        !_celebrationShownThisEntry &&
        !ref.read(celebrationPopupShownProvider)) {
      _celebrationShownThisEntry = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || GoRouterState.of(context).uri.path != '/') return;
        ref.read(celebrationPopupShownProvider.notifier).mark(true);
        unawaited(_showDiwaliCelebration(branchId, branchName));
      });
    }

    // Confetti for a real rank #1, once a day (see RankCelebration).
    final top = homeState.topCarpenters.isNotEmpty
        ? homeState.topCarpenters.first
        : null;
    final topKey = top?.userId;
    if (topKey != null &&
        topKey != _confettiPlayedKey &&
        RankCelebration.isRealLeader(
          topUserId: topKey,
          myUserId: homeState.userDocId,
          topPoints: top!.points,
        )) {
      _confettiPlayedKey = topKey;
      unawaited(
        RankCelebration.claimToday(topKey).then((play) {
          if (play && mounted) _confettiController.play();
        }),
      );
    }

    AppLogger.data('Home build · loading=${homeState.loading}');

    return Scaffold(
      backgroundColor: canvas,
      // Wide screens (web, tablet) have the side rail as their only menu;
      // a second, drawer menu there showed two side panels.
      drawer: context.isWideScreen
          ? null
          : HomeDrawer(
              homeState: homeState,
              appVersion: _appVersion,
              onLogout: _handleLogout,
            ),
      appBar: CarpenterTopNavBar(
        topInset: CarpenterShellLayout.topInset(mq),
        title: AppLocalizations.of(context)!.appName,
        backgroundColor: bg,
        foregroundColor: fg,
        leading: context.isWideScreen
            ? null
            : Builder(
                builder: (ctx) => IconButton(
                  icon: Icon(Icons.menu_rounded, color: fg),
                  onPressed: () => Scaffold.of(ctx).openDrawer(),
                  tooltip: AppLocalizations.of(context)!.menu,
                ),
              ),
        center: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: context.themePrimary.withValues(alpha: 0.10),
                borderRadius: AppRadius.sm8,
                border: Border.all(
                  color: context.themePrimary.withValues(alpha: 0.18),
                ),
              ),
              child: ClipRRect(
                borderRadius: AppRadius.sm8,
                child: Image.asset(
                  'assets/images/balaji_point_logo.png',
                  width: 36,
                  height: 36,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Icon(
                    Icons.storefront_rounded,
                    color: context.themePrimary,
                    size: 20,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppLocalizations.of(context)!.appName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.h5(color: fg),
                  ),
                  // The member's branch name; the tagline only until it loads.
                  Text(
                    ref.watch(currentBranchProvider).asData?.value?.name ??
                        l10n.rewardsLoyaltyProgram,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption(
                      color: fg.withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        // Exactly two actions: Catalogs and Profile. (Theme switch lives
        // in Profile.)
        actions: [
          IconButton(
            tooltip: l10n.catalogs,
            icon: Icon(Icons.menu_book_rounded, color: fg),
            onPressed: () => context.push('/catalogs'),
          ),
          _ProfileAvatarButton(imageUrl: homeState.profileImage),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: () => ref.read(homeProvider.notifier).refresh(),
            color: context.themePrimary,
            backgroundColor: context.themeSurface,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(bottom: bottomPadding),
              child: ResponsiveContainer(
                maxWidth: 600,
                padding: const EdgeInsets.symmetric(horizontal: 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const BranchBanner(
                      margin: EdgeInsets.fromLTRB(16, 10, 16, 0),
                    ),
                    // Hero card
                    RepaintBoundary(
                      child: showHeroLoading
                          ? const HomeHeroCardShimmer()
                          : HomeHeroCard(homeState: displayHomeState),
                    ),

                    // Hidden while the branch's Diwali celebration is on.
                    if (!celebrationEnabled) const HomeAddBillCard(),

                    const FestivalGreetingCard(),

                    // Offers
                    if (homeState.offersLoading ||
                        homeState.offers.isNotEmpty) ...[
                      HomeSectionTitle(
                        icon: Icons.local_offer_rounded,
                        title: l10n.latestOffers,
                      ),
                      RepaintBoundary(
                        child: homeState.offersLoading
                            ? SizedBox(
                                height: OffersCarousel.cardHeightFor(
                                  MediaQuery.sizeOf(context).width,
                                ),
                                child: const ShimmerOfferCard(),
                              )
                            : OffersCarousel(
                                offers: homeState.offers,
                                myPoints: homeState.points,
                              ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],

                    // Greeting banner — shown after offers
                    if (!homeState.greetingLoading &&
                        homeState.greeting != null)
                      if (_dismissedGreetingId != homeState.greeting!.id) ...[
                        HomeSectionTitle(
                          icon: Icons.campaign_rounded,
                          title: l10n.homeAnnouncements,
                        ),
                        HomeGreetingBanner(
                          greeting: homeState.greeting!,
                          onDismiss: () async {
                            setState(
                              () =>
                                  _dismissedGreetingId = homeState.greeting!.id,
                            );
                            final prefs = await SharedPreferences.getInstance();
                            await prefs.setString(
                              'dismissedGreetingId',
                              homeState.greeting!.id,
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],

                    // Today's Winner — standalone card
                    RepaintBoundary(child: const HomeTodaysWinnerCard()),

                    if (homeState.topCarpenters.isNotEmpty)
                      const SizedBox(height: AppSpacing.md),

                    // Your Position — standalone card
                    RepaintBoundary(
                      child: HomeYourPositionCard(homeState: displayHomeState),
                    ),

                    if (homeState.userRank != null)
                      const SizedBox(height: AppSpacing.md),

                    // Top Carpenters podium + top-10 list
                    RepaintBoundary(
                      child: HomeTopCarpenters(homeState: homeState),
                    ),

                    const SizedBox(height: AppSpacing.md),

                    // Feature highlights
                    RepaintBoundary(child: const HomeFeatureHighlights()),

                    const SizedBox(height: AppSpacing.sectionGap),
                  ],
                ),
              ),
            ),
          ),

          // Confetti overlay
          Align(
            alignment: Alignment.topCenter,
            child: RepaintBoundary(
              child: IgnorePointer(
                child: ConfettiWidget(
                  confettiController: _confettiController,
                  blastDirection: pi / 2,
                  maxBlastForce: 5,
                  minBlastForce: 2,
                  emissionFrequency: 0.05,
                  numberOfParticles: 20,
                  gravity: 0.3,
                  shouldLoop: false,
                  colors: [
                    AppColors.warning,
                    AppColors.warning,
                    context.themeError,
                    context.themeSecondary,
                    context.themePrimary,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showDiwaliCelebration(
    String branchId,
    String fallbackBranchName,
  ) async {
    final service = BranchCelebrationService();
    var resolvedBranchId = branchId;
    if (resolvedBranchId.isEmpty) {
      try {
        resolvedBranchId = await service.getCurrentBranchId() ?? '';
      } catch (error) {
        AppLogger.warning('Could not resolve celebration branch: $error');
      }
    }
    if (resolvedBranchId.isEmpty) {
      _celebrationShownThisEntry = false;
      ref.read(celebrationPopupShownProvider.notifier).mark(false);
      return;
    }
    String branchName = fallbackBranchName;
    try {
      branchName = await service.loadBranchName(resolvedBranchId);
    } catch (error) {
      AppLogger.warning('Could not load celebration branch name: $error');
      branchName = fallbackBranchName.isEmpty
          ? resolvedBranchId
          : fallbackBranchName;
    }
    if (!mounted || GoRouterState.of(context).uri.path != '/') return;
    late final BranchCelebrationSummary summary;
    try {
      summary = await ref.read(
        branchCelebrationSummaryProvider(resolvedBranchId).future,
      );
    } catch (error) {
      AppLogger.warning('Could not load branch celebration users: $error');
      if (mounted) {
        _celebrationShownThisEntry = false;
        ref.read(celebrationPopupShownProvider.notifier).mark(false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.diwaliPrizeLoadFailed),
          ),
        );
      }
      return;
    }
    if (!mounted || GoRouterState.of(context).uri.path != '/') return;
    Telemetry.celebrationPopupShown();
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) =>
          DiwaliCelebrationDialog(branchName: branchName, summary: summary),
    );
  }
}

// ---------------------------------------------------------------------------
// _ProfileAvatarButton
// ---------------------------------------------------------------------------

class _ProfileAvatarButton extends StatelessWidget {
  const _ProfileAvatarButton({required this.imageUrl});

  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    return IconButton(
      tooltip: AppLocalizations.of(context)!.profile,
      onPressed: () => context.go('/profile'),
      icon: CircleAvatar(
        radius: 16,
        backgroundColor: context.themePrimary.withValues(alpha: 0.12),
        foregroundImage: url.isEmpty ? null : NetworkImage(url),
        child: Icon(
          Icons.person_rounded,
          size: 18,
          color: context.themePrimary,
        ),
      ),
    );
  }
}

/// Asks to confirm, then logs the member out (push token, points, cached
/// screens, session) and goes to login. Used by the phone side menu and the
/// wide-screen side rail.
/// Everything a member's logout clears on this phone: push token, points,
/// cached home and wallet, and the saved session. Also used after a member
/// deletes their account.
Future<void> memberSessionCleanup(WidgetRef ref) async {
  await FCMService().deleteToken();
  ref.read(carpenterPointsProvider.notifier).resetForLogout();
  // The next person to log in on this phone may be in another branch.
  ref.invalidate(branchCelebrationEnabledProvider);
  ref.invalidate(celebrationPopupShownProvider);
  ref.invalidate(homeProvider);
  ref.invalidate(walletProvider);
  ref.invalidate(walletBillsProvider);
  await SessionService().clearSession();
}

Future<void> memberLogout(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context)!;
  final shouldLogout = await showDialog<bool>(
    context: context,
    builder: (ctx) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: AppRadius.all24),
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 32),
      backgroundColor: Theme.of(ctx).colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 32, 32, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.themeError.withValues(alpha: 0.08),
              ),
              child: Icon(
                Icons.logout_rounded,
                color: context.themeError,
                size: 26,
              ),
            ),
            const SizedBox(height: 20),
            AppText.h4(l10n.logout),
            const SizedBox(height: AppSpacing.sm),
            AppText.body(
              l10n.logoutConfirmation,
              textAlign: TextAlign.center,
              color: context.themeTextPrimary.withValues(alpha: 0.75),
            ),
            const SizedBox(height: AppSpacing.sectionGap),
            Row(
              children: [
                Expanded(
                  child: AppButton.outline(
                    label: l10n.no,
                    onPressed: () => Navigator.of(ctx).pop(false),
                    verticalPadding: 12,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppButton(
                    label: l10n.yes,
                    onPressed: () => Navigator.of(ctx).pop(true),
                    variant: AppButtonVariant.danger,
                    verticalPadding: 12,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  if (shouldLogout != true || !context.mounted) return;
  final l10n2 = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  final errorColor = context.themeError;
  final router = GoRouter.of(context);
  await ref.withLoader(() async {
    try {
      await memberSessionCleanup(ref);
      router.go('/login');
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('${l10n2.logoutFailed}: $e'),
          backgroundColor: errorColor,
        ),
      );
    }
  }, message: l10n2.loggingOut);
}
