import 'package:balaji_points/core/design/app_radius.dart';
import 'package:balaji_points/core/design/app_typography.dart';
import 'package:balaji_points/core/points/leaderboard_group.dart';
import 'package:balaji_points/core/firebase/app_firestore.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/services/branch/current_branch_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class SkippedSpinHistory extends StatelessWidget {
  const SkippedSpinHistory({
    super.key,
    required this.group,
    required this.month,
  });

  final LeaderboardGroup group;
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final branchId = CurrentBranchService.adminBranchId;
    if (branchId == null || branchId.isEmpty) return const SizedBox.shrink();
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: appFirestore
          .collection('spin_history')
          .where('branchId', isEqualTo: branchId)
          .snapshots(),
      builder: (context, snapshot) {
        final skipped =
            (snapshot.data?.docs ?? []).map((doc) => doc.data()).where((data) {
              final date = DateTime.tryParse(data['date'] as String? ?? '');
              return data['status'] == 'skipped' &&
                  data['group'] == group.id &&
                  date != null &&
                  date.year == month.year &&
                  date.month == month.month;
            }).toList()..sort(
              (a, b) => (b['date'] as String).compareTo(a['date'] as String),
            );
        if (skipped.isEmpty && !snapshot.hasError) {
          return const SizedBox.shrink();
        }
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: AppRadius.all16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.spinSkippedHistory,
                style: AppTypography.section(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              if (snapshot.hasError)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    l10n.errorLoadingData,
                    style: AppTypography.bodySmall(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                )
              else if (skipped.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(l10n.spinNoSkippedHistory),
                )
              else
                for (final item in skipped)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.event_busy_rounded,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(
                      item['reason'] == 'sunday'
                          ? l10n.spinSkippedSunday
                          : l10n.spinSkippedMinimum,
                    ),
                    subtitle: Text(
                      '${item['date']} · ${l10n.spinSkippedCount('${item['eligibleCount'] ?? 0}', '${item['minEligible'] ?? 5}')}',
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}
