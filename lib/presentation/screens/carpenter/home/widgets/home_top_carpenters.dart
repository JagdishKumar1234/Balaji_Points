import 'package:balaji_points/core/spin/spin_prizes.dart';
import 'package:balaji_points/presentation/widgets/shared/spin_prize_image.dart';
import 'package:balaji_points/core/firebase/app_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:balaji_points/services/branch/current_branch_service.dart';
import 'package:balaji_points/services/branch/daily_winner_scope.dart';
import 'package:balaji_points/core/points/leaderboard_group.dart';
import 'package:balaji_points/presentation/widgets/shared/group_labels.dart';
import 'package:balaji_points/core/design/app_radius.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:balaji_points/core/design/app_colors.dart';
import 'package:balaji_points/core/design/app_typography.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/core/utils/points_utils.dart';
import 'package:balaji_points/providers/home_provider.dart';
import 'package:balaji_points/presentation/widgets/shared/app_text.dart';
import 'package:balaji_points/presentation/widgets/shared/shimmer_loading.dart';
import 'package:balaji_points/presentation/widgets/carpenter/top_carpenters_display.dart';
import 'package:balaji_points/presentation/widgets/carpenter/top_carpenters_list.dart';
import 'package:balaji_points/presentation/widgets/shared/draw_rules_sheet.dart';

// ---------------------------------------------------------------------------
// Podium + top-10 list card  (no winner / position strips inside anymore)
// ---------------------------------------------------------------------------

class HomeTopCarpenters extends StatelessWidget {
  final HomeState homeState;
  const HomeTopCarpenters({super.key, required this.homeState});

  @override
  Widget build(BuildContext context) {
    final cardColor = context.themeSurface;
    final top3 = homeState.topCarpenters.take(3).toList();

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: AppRadius.forCard,
        border: Border.all(color: context.themeBorder),
      ),
      child: Column(
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.15),
                    borderRadius: AppRadius.sm8,
                  ),
                  child: const Icon(
                    Icons.emoji_events_rounded,
                    size: 18,
                    color: AppColors.warning,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        homeState.rankingGroup?.boardTitle(context) ??
                            AppLocalizations.of(context)!.topCarpentersTitle,
                        style: AppTypography.h5(
                          color: context.themeTextPrimary,
                        ),
                      ),
                      if (!homeState.rankingsLoading &&
                          homeState.rankingTotal > 0)
                        AppText.labelSmall(
                          AppLocalizations.of(
                            context,
                          )!.membersInYourGroup('${homeState.rankingTotal}'),
                          color: context.themeTextSecondary,
                        ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () => context.push('/notifications'),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppText.labelSmall(
                        AppLocalizations.of(context)!.leaderboard,
                        color: context.themeContentColor,
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: context.themePrimary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Podium
          if (homeState.rankingsLoading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: ShimmerTopCarpenters(),
            )
          else if (top3.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: TopCarpentersDisplay(
                topCarpenters: top3,
                currentUser: homeState.topCarpenters
                    .cast<CarpenterRank?>()
                    .firstWhere(
                      (c) => c?.userId == homeState.userDocId,
                      orElse: () => null,
                    ),
              ),
            )
          else
            Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: AppText.muted(
                  AppLocalizations.of(context)!.noRankingYet,
                ),
              ),
            ),

          // Full top-10 list
          if (!homeState.rankingsLoading && homeState.topCarpenters.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: TopCarpentersList(
                carpenters: homeState.topCarpenters,
                showViewAll: false,
              ),
            )
          else
            const SizedBox(height: 12),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// TODAY'S WINNER  — reads from daily_winners/{YYYY-MM-DD} set by admin spin
// ---------------------------------------------------------------------------

class HomeTodaysWinnerCard extends ConsumerWidget {
  const HomeTodaysWinnerCard({super.key});

  static String get _todayKey {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Each branch draws one winner per role group; members only ever see
    // their own branch's winner for their own group.
    final branchId = ref.watch(currentBranchProvider).asData?.value?.id;
    final role = ref.watch(
      homeProvider.select((s) => s.userData?['role'] as String?),
    );
    final hasProfile = ref.watch(
      homeProvider.select((s) => s.userData != null),
    );
    final myId = ref.watch(homeProvider.select((s) => s.userDocId));
    final group = LeaderboardGroups.of(role);
    if (!hasProfile || group == null || branchId == null || branchId.isEmpty) {
      return _WinnerCardShell(
        isDark: isDark,
        showRules: false,
        child: _WinnerShimmer(isDark: isDark),
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: appFirestore
          .collection('daily_winners')
          .doc(DailyWinnerScope.docId(branchId, group, _todayKey))
          .snapshots(),
      builder: (context, snap) {
        // Loading
        if (snap.connectionState == ConnectionState.waiting) {
          return _WinnerCardShell(
            isDark: isDark,
            showRules: false,
            child: _WinnerShimmer(isDark: isDark),
          );
        }

        // No winner yet today — show placeholder card
        final data = snap.data?.data();
        if (data == null) {
          return _WinnerCardShell(
            isDark: isDark,
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.warning.withValues(alpha: 0.12),
                    border: Border.all(
                      color: AppColors.warning.withValues(alpha: 0.30),
                      width: 2,
                    ),
                  ),
                  child: const Icon(
                    Icons.emoji_events_rounded,
                    color: AppColors.warning,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppLocalizations.of(
                          context,
                        )!.todaysWinnerYourGroup(group.shortLabel(context)),
                        style: AppTypography.overline(
                          color: AppColors.warning,
                        ).copyWith(letterSpacing: 0.8),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        AppLocalizations.of(context)!.noWinnerToday,
                        style: AppTypography.h5(
                          color: context.themeTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        AppLocalizations.of(context)!.drawNotHappenedYet,
                        style: AppTypography.caption(
                          color: context.themeTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.10),
                    borderRadius: AppRadius.md12,
                  ),
                  child: Icon(
                    Icons.hourglass_top_rounded,
                    color: AppColors.warning.withValues(alpha: 0.60),
                    size: 22,
                  ),
                ),
              ],
            ),
          );
        }

        final name = (data['carpenterName'] as String? ?? '').trim();
        final photo = (data['carpenterPhoto'] as String? ?? '').trim();
        final displayName = name.isEmpty
            ? AppLocalizations.of(context)!.carpenter
            : name;
        final hasPhoto = photo.isNotEmpty;
        final l10n = AppLocalizations.of(context)!;
        // The wheel prize saved with the winner (none on old winners).
        final prize = spinPrizeById(data['prizeId'] as String?);
        final isMe =
            myId != null &&
            myId.isNotEmpty &&
            (data['carpenterId'] as String? ?? '') == myId;

        return _WinnerCardShell(
          isDark: isDark,
          child: Row(
            children: [
              // Avatar: photo or initials circle
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.warning.withValues(alpha: 0.18),
                      border: Border.all(
                        color: AppColors.warning.withValues(alpha: 0.5),
                        width: 2,
                      ),
                    ),
                    child: hasPhoto
                        ? ClipOval(
                            child: Image.network(
                              photo,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  _InitialsCircle(name: displayName),
                            ),
                          )
                        : _InitialsCircle(name: displayName),
                  ),
                  // Trophy badge bottom-right
                  Positioned(
                    bottom: -4,
                    right: -4,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: AppColors.warning,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.emoji_events_rounded,
                        color: AppColors.white,
                        size: 12,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(width: 14),

              // Name + label
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isMe
                          ? l10n.spinYouWon
                          : l10n.todaysWinnerYourGroup(
                              group.shortLabel(context),
                            ),
                      key: const ValueKey('home-spin-winner-label'),
                      style: AppTypography.overline(
                        color: AppColors.warning,
                      ).copyWith(letterSpacing: 0.8),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.h5(color: context.themeTextPrimary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      prize != null
                          ? l10n.spinWonPrize(spinPrizeLabel(context, prize))
                          : l10n.selectedViaDailySpin(_todayKey),
                      key: const ValueKey('home-spin-prize'),
                      style: prize != null
                          ? AppTypography.label(color: context.themeTextPrimary)
                          : AppTypography.caption(
                              color: context.themeTextSecondary,
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),

              // The prize picture (crown for old winners with no prize).
              if (prize != null)
                SpinPrizeImage(prize: prize, size: 64)
              else
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.14),
                    borderRadius: AppRadius.md12,
                  ),
                  child: const Icon(
                    Icons.workspace_premium_rounded,
                    color: AppColors.warning,
                    size: 24,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _WinnerCardShell extends StatelessWidget {
  final bool isDark;
  final Widget child;

  /// The "Draw rules" link under the card (App Store rule 5.3: contest
  /// rules in the app). Off while loading.
  final bool showRules;
  const _WinnerCardShell({
    required this.isDark,
    required this.child,
    this.showRules = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkPendingSoft : AppColors.goldSoft,
        borderRadius: AppRadius.all16,
        border: Border.all(
          color: AppColors.warning.withValues(alpha: isDark ? 0.45 : 0.35),
          width: 1.5,
        ),
      ),
      child: !showRules
          ? child
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                child,
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    key: const ValueKey('home-draw-rules'),
                    onPressed: () => showDrawRulesSheet(context),
                    style: TextButton.styleFrom(
                      foregroundColor: context.themeTextSecondary,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    icon: const Icon(Icons.info_outline_rounded, size: 16),
                    label: Text(
                      AppLocalizations.of(context)!.drawRulesLink,
                      style: AppTypography.caption(
                        color: context.themeTextSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _InitialsCircle extends StatelessWidget {
  final String name;
  const _InitialsCircle({required this.name});

  String get _initials {
    final parts = name.trim().split(' ');
    if (parts.length == 1)
      return parts[0].isNotEmpty ? parts[0][0].toUpperCase() : '?';
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        _initials,
        style: AppTypography.labelLarge(
          color: AppColors.warning,
        ).copyWith(fontWeight: FontWeight.w900),
      ),
    );
  }
}

class _WinnerShimmer extends StatelessWidget {
  final bool isDark;
  const _WinnerShimmer({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final shimmerColor = isDark
        ? AppColors.white.withValues(alpha: 0.08)
        : AppColors.black.withValues(alpha: 0.06);
    return Row(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: shimmerColor,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(height: 10, width: 100, color: shimmerColor),
              const SizedBox(height: 8),
              Container(height: 16, width: 160, color: shimmerColor),
              const SizedBox(height: 6),
              Container(height: 10, width: 120, color: shimmerColor),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// YOUR POSITION  — standalone card for home page
// ---------------------------------------------------------------------------

class HomeYourPositionCard extends StatelessWidget {
  final HomeState homeState;
  const HomeYourPositionCard({super.key, required this.homeState});

  @override
  Widget build(BuildContext context) {
    if (homeState.userRank == null) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Find current user's entry for points display
    final userEntry = homeState.topCarpenters.cast<CarpenterRank?>().firstWhere(
      (c) => c?.userId == homeState.userDocId,
      orElse: () => null,
    );
    final pts = userEntry?.points ?? homeState.points;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.primary,
        borderRadius: AppRadius.all16,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            // Rank badge
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.white.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.6),
                  width: 2,
                ),
              ),
              child: Center(
                child: Text(
                  '#${homeState.userRank}',
                  style: AppTypography.h5(
                    color: AppColors.white,
                  ).copyWith(fontWeight: FontWeight.w900),
                ),
              ),
            ),

            const SizedBox(width: 14),

            // Name + label
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.yourPosition,
                    style: AppTypography.overline(
                      color: AppColors.white.withValues(alpha: 0.65),
                    ).copyWith(letterSpacing: 0.8),
                  ),
                  if (homeState.rankingTotal > 0)
                    Text(
                      l10n.rankOfTotal(
                        '${homeState.userRank}',
                        '${homeState.rankingTotal}',
                      ),
                      style: AppTypography.labelSmall(color: AppColors.warning),
                    ),
                  const SizedBox(height: 3),
                  Text(
                    homeState.displayName,
                    style: AppTypography.h5(color: AppColors.white),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(
                        Icons.stars_rounded,
                        color: AppColors.warning,
                        size: 14,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        AppLocalizations.of(
                          context,
                        )!.ptsValue(PointsUtils.formatPoints(pts)),
                        style: AppTypography.labelMedium(
                          color: AppColors.white,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Leaderboard icon button
            GestureDetector(
              onTap: () => context.push('/notifications'),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.white.withValues(alpha: 0.12),
                  borderRadius: AppRadius.md12,
                ),
                child: const Icon(
                  Icons.leaderboard_rounded,
                  color: AppColors.white,
                  size: 22,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
