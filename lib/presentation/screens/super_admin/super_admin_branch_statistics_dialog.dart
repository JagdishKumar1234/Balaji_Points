import 'dart:math' as math;

import 'package:balaji_points/core/design/app_colors.dart';
import 'package:balaji_points/core/design/app_spacing.dart';
import 'package:balaji_points/core/firebase/app_firestore.dart';
import 'package:balaji_points/core/models/super_admin_branch_summary.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/screens/super_admin/super_admin_loading_view.dart';
import 'package:balaji_points/presentation/widgets/shared/app_loader.dart';
import 'package:balaji_points/services/branch/branch_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class SuperAdminStatisticsButton extends StatelessWidget {
  const SuperAdminStatisticsButton({
    super.key,
    required this.compact,
    required this.onPressed,
  });

  final bool compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Tooltip(
      message: l10n.superAdminStatistics,
      child: FilledButton.icon(
        key: const ValueKey('super-admin-statistics'),
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.gold,
          foregroundColor: AppColors.primary,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          visualDensity: VisualDensity.compact,
        ),
        icon: const Icon(Icons.bar_chart_rounded, size: 18),
        label: Text(
          compact ? l10n.superAdminStatisticsShort : l10n.superAdminStatistics,
          maxLines: 1,
        ),
      ),
    );
  }
}

class SuperAdminBranchStatisticsDialog extends StatefulWidget {
  const SuperAdminBranchStatisticsDialog({super.key});

  @override
  State<SuperAdminBranchStatisticsDialog> createState() =>
      _SuperAdminBranchStatisticsDialogState();
}

class _SuperAdminBranchStatisticsDialogState
    extends State<SuperAdminBranchStatisticsDialog> {
  late Stream<QuerySnapshot<Map<String, dynamic>>> _branchStream;
  late Stream<QuerySnapshot<Map<String, dynamic>>> _userStream;
  final _verticalController = ScrollController();
  final _horizontalController = ScrollController();

  @override
  void initState() {
    super.initState();
    _startStreams();
  }

  void _startStreams() {
    _branchStream = BranchService().watchAllBranches();
    _userStream = appFirestore.collection('users').snapshots();
  }

  void _retry() => setState(_startStreams);

  @override
  void dispose() {
    _verticalController.dispose();
    _horizontalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final l10n = AppLocalizations.of(context)!;
    if (size.width < 600) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.white,
            title: Text(l10n.superAdminStatistics),
            leading: CloseButton(
              color: AppColors.white,
              onPressed: () => Navigator.pop(context),
            ),
          ),
          body: _buildContent(l10n),
        ),
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      child: SizedBox(
        width: math.min(1100.0, size.width - AppSpacing.lg * 2),
        height: math.min(760.0, size.height - AppSpacing.lg * 2),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  const Icon(Icons.bar_chart_rounded),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      l10n.superAdminStatistics,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  const CloseButton(),
                ],
              ),
            ),
            Divider(height: 1, color: Theme.of(context).dividerColor),
            Expanded(child: _buildContent(l10n)),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(AppLocalizations l10n) =>
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _branchStream,
        builder: (context, branchSnap) {
          if (branchSnap.hasError) {
            return _LoadError(
              message: l10n.branchesCouldNotBeLoaded,
              retryLabel: l10n.tryAgain,
              onRetry: _retry,
            );
          }
          if (!branchSnap.hasData) {
            return SuperAdminLoadingView(label: l10n.loadingBranches);
          }

          final branches = branchSnap.data!.docs;
          if (branches.isEmpty) {
            return Center(child: Text(l10n.noBranchesYet));
          }

          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _userStream,
            builder: (context, userSnap) {
              if (userSnap.hasError) {
                return _LoadError(
                  message: l10n.superAdminBranchSummaryLoadError,
                  retryLabel: l10n.tryAgain,
                  onRetry: _retry,
                );
              }
              if (!userSnap.hasData) {
                return const Center(child: AppLoader());
              }

              final summary = SuperAdminBranchSummary.fromDocuments(
                branches: branches,
                users: userSnap.data!.docs,
              );
              return _BranchStatisticsTable(
                summary: summary,
                verticalController: _verticalController,
                horizontalController: _horizontalController,
              );
            },
          );
        },
      );
}

class _BranchStatisticsTable extends StatelessWidget {
  const _BranchStatisticsTable({
    required this.summary,
    required this.verticalController,
    required this.horizontalController,
  });

  final SuperAdminBranchSummary summary;
  final ScrollController verticalController;
  final ScrollController horizontalController;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final totalStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold);

    DataCell cell(String value, {bool total = false}) =>
        DataCell(Text(value, style: total ? totalStyle : null));

    List<DataCell> cells(BranchUserCounts counts, {bool total = false}) => [
      cell(
        total ? l10n.superAdminSummaryTotal : counts.branchName,
        total: total,
      ),
      cell('${counts.carpenters}', total: total),
      cell('${counts.interiorDesigners}', total: total),
      cell('${counts.engineers}', total: total),
      cell('${counts.architects}', total: total),
      cell('${counts.branchAdmins}', total: total),
      cell('${counts.iosUsers}', total: total),
      cell('${counts.androidUsers}', total: total),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.superAdminBranchUserSummaryTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                l10n.superAdminBranchUserSummaryPlatformNote,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm,
              0,
              AppSpacing.sm,
              AppSpacing.md,
            ),
            child: Scrollbar(
              controller: verticalController,
              thumbVisibility: true,
              notificationPredicate: (notification) =>
                  notification.metrics.axis == Axis.vertical,
              child: SingleChildScrollView(
                controller: verticalController,
                child: Scrollbar(
                  controller: horizontalController,
                  thumbVisibility: true,
                  notificationPredicate: (notification) =>
                      notification.metrics.axis == Axis.horizontal,
                  child: SingleChildScrollView(
                    controller: horizontalController,
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      key: const ValueKey('super-admin-branch-user-summary'),
                      headingRowHeight: 48,
                      dataRowMinHeight: 40,
                      dataRowMaxHeight: 52,
                      horizontalMargin: 12,
                      columnSpacing: 20,
                      columns: [
                        DataColumn(label: Text(l10n.branch)),
                        DataColumn(
                          label: Text(l10n.superAdminSummaryCarpenters),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text(l10n.superAdminSummaryInteriorDesigners),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text(l10n.superAdminSummaryEngineers),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text(l10n.superAdminSummaryArchitects),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text(l10n.superAdminSummaryBranchAdmins),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text(l10n.superAdminSummaryIosUsers),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text(l10n.superAdminSummaryAndroidUsers),
                          numeric: true,
                        ),
                      ],
                      rows: [
                        for (final branch in summary.branches)
                          DataRow(cells: cells(branch)),
                        DataRow(cells: cells(summary.total, total: true)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off_rounded,
            color: Theme.of(context).colorScheme.error,
            size: 32,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.sm),
          FilledButton.tonalIcon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(retryLabel),
          ),
        ],
      ),
    ),
  );
}
