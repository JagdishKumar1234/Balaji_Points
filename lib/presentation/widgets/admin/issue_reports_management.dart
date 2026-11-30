import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:balaji_points/core/design/app_colors.dart';
import 'package:balaji_points/core/design/app_radius.dart';
import 'package:balaji_points/core/design/app_typography.dart';
import 'package:balaji_points/core/logger.dart';
import 'package:balaji_points/core/models/issue_report.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/screens/common/contact/contact_us_page.dart';
import 'package:balaji_points/presentation/screens/common/issues/report_issue_page.dart';
import 'package:balaji_points/presentation/widgets/shared/app_button.dart';
import 'package:balaji_points/presentation/widgets/shared/app_loader.dart';
import 'package:balaji_points/presentation/widgets/shared/empty_state.dart';
import 'package:balaji_points/presentation/widgets/shared/full_screen_image_viewer.dart';
import 'package:balaji_points/services/platform/issue_report_service.dart';

/// Report issues (branch admin): Open / Resolved lists of the issues this
/// branch's members reported. Tap one for the details, photos and the
/// Mark resolved button.
class IssueReportsManagement extends ConsumerStatefulWidget {
  const IssueReportsManagement({super.key, required this.branchId});

  final String branchId;

  @override
  ConsumerState<IssueReportsManagement> createState() =>
      _IssueReportsManagementState();
}

class _IssueReportsManagementState
    extends ConsumerState<IssueReportsManagement> {
  bool _showResolved = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final async = ref.watch(issueReportsProvider(widget.branchId));
    return async.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => const Center(child: AppLoader()),
      error: (e, _) {
        final denied = e is FirebaseException && e.code == 'permission-denied';
        if (!denied) AppLogger.error('Issue reports failed to load', e);
        return Center(
          child: EmptyState(
            icon: denied ? Icons.lock_outline_rounded : Icons.wifi_off_rounded,
            title: denied ? l10n.issuesNoAccess : l10n.issueLoadFailed,
          ),
        );
      },
      data: (all) {
        final open = all.where((r) => r.isOpen).toList();
        final done = all.where((r) => !r.isOpen).toList();
        final list = _showResolved ? done : open;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text('${l10n.enquiriesOpen} (${open.length})'),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('${l10n.enquiriesResolved} (${done.length})'),
                  ),
                ],
                selected: {_showResolved},
                showSelectedIcon: false,
                onSelectionChanged: (s) =>
                    setState(() => _showResolved = s.first),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Center(
                      child: EmptyState(
                        icon: Icons.task_alt_rounded,
                        title: l10n.issuesEmpty,
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => _IssueTile(
                        report: list[i],
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => IssueReportDetailPage(
                              branchId: widget.branchId,
                              reportId: list[i].id,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _IssueTile extends StatelessWidget {
  const _IssueTile({required this.report, required this.onTap});

  final IssueReport report;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final r = report;
    final when = r.createdAt == null
        ? ''
        : DateFormat('d MMM, h:mm a').format(r.createdAt!);
    final who = [
      r.name,
      enquiryRoleLabel(context, r.role),
    ].where((s) => s.isNotEmpty).join(' · ');

    return Material(
      color: context.themeCard,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.forCard,
        side: BorderSide(color: context.themeBorder),
      ),
      child: InkWell(
        borderRadius: AppRadius.forCard,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _CategoryPill(category: r.category),
                  if (r.attachments.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.photo_rounded,
                      size: 16,
                      color: context.themeTextMuted,
                    ),
                    Text(
                      ' ${r.attachments.length}',
                      style: AppTypography.caption(
                        color: context.themeTextMuted,
                      ),
                    ),
                  ],
                  const Spacer(),
                  Text(
                    when,
                    style: AppTypography.caption(color: context.themeTextMuted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                r.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.labelLarge(
                  color: context.themeTextPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                r.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodySmall(
                  color: context.themeTextSecondary,
                ),
              ),
              if (who.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.person_rounded,
                      size: 16,
                      color: context.themeTextMuted,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        who,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption(
                          color: context.themeTextSecondary,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: context.themeTextMuted,
                      semanticLabel: l10n.issueDetails,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({required this.category});
  final IssueCategory category;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: context.themeGoldSoft,
      borderRadius: AppRadius.pill,
    ),
    child: Text(
      issueCategoryLabel(AppLocalizations.of(context)!, category),
      style: AppTypography.labelSmall(color: context.themePrimary),
    ),
  );
}

/// One issue: title, category, status, who reported it (with Call),
/// description and photos (tap to zoom). Mark resolved / Reopen is fixed
/// at the bottom. Follows the live list, so it updates in place.
class IssueReportDetailPage extends ConsumerStatefulWidget {
  const IssueReportDetailPage({
    super.key,
    required this.branchId,
    required this.reportId,
  });

  final String branchId;
  final String reportId;

  @override
  ConsumerState<IssueReportDetailPage> createState() =>
      _IssueReportDetailPageState();
}

class _IssueReportDetailPageState extends ConsumerState<IssueReportDetailPage> {
  bool _saving = false;

  Future<void> _toggle(IssueReport r) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final errorColor = context.themeError;
    setState(() => _saving = true);
    try {
      await ref.read(issueReportServiceProvider).setResolved(r, r.isOpen);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            r.isOpen ? l10n.issueMarkedResolved : l10n.issueReopened,
          ),
        ),
      );
    } catch (e) {
      AppLogger.error('Issue update failed', e);
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.issueUpdateFailed),
          backgroundColor: errorColor,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final reports = ref.watch(issueReportsProvider(widget.branchId)).asData;
    IssueReport? report;
    for (final r in reports?.value ?? const <IssueReport>[]) {
      if (r.id == widget.reportId) report = r;
    }

    return Scaffold(
      backgroundColor: context.themeBackground,
      appBar: AppBar(title: Text(l10n.issueDetails), centerTitle: false),
      body: report == null
          ? Center(
              child: reports == null
                  ? const AppLoader()
                  : EmptyState(
                      icon: Icons.search_off_rounded,
                      title: l10n.issueLoadFailed,
                    ),
            )
          : _body(context, report),
      bottomNavigationBar: report == null ? null : _footer(context, report),
    );
  }

  Widget _body(BuildContext context, IssueReport r) {
    final l10n = AppLocalizations.of(context)!;
    final fmt = DateFormat('d MMM yyyy, h:mm a');
    final role = enquiryRoleLabel(context, r.role);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Row(
              children: [
                _CategoryPill(category: r.category),
                const SizedBox(width: 8),
                _StatusPill(open: r.isOpen),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              r.title,
              style: AppTypography.h5(color: context.themeTextPrimary),
            ),
            if (r.createdAt != null) ...[
              const SizedBox(height: 4),
              Text(
                fmt.format(r.createdAt!),
                style: AppTypography.caption(color: context.themeTextMuted),
              ),
            ],
            if (!r.isOpen && r.resolvedAt != null) ...[
              const SizedBox(height: 2),
              Text(
                l10n.issueResolvedOn(fmt.format(r.resolvedAt!)),
                style: AppTypography.caption(color: context.themeSuccessText),
              ),
            ],
            const SizedBox(height: 16),
            _Section(
              title: l10n.issueReportedBy,
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: context.themeGoldSoft,
                    child: Icon(
                      Icons.person_rounded,
                      color: context.themePrimary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.name.isEmpty ? '—' : r.name,
                          style: AppTypography.labelLarge(
                            color: context.themeTextPrimary,
                          ),
                        ),
                        Text(
                          [
                            role,
                            r.phone,
                          ].where((s) => s.isNotEmpty).join(' · '),
                          style: AppTypography.caption(
                            color: context.themeTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (r.phone.isNotEmpty)
                    IconButton.filledTonal(
                      tooltip: r.phone,
                      icon: const Icon(Icons.call_rounded),
                      onPressed: () =>
                          launchUrl(Uri(scheme: 'tel', path: '+91${r.phone}')),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _Section(
              title: l10n.issueDescriptionLabel,
              child: SelectableText(
                r.description,
                style: AppTypography.bodyMedium(
                  color: context.themeTextPrimary,
                ),
              ),
            ),
            if (r.attachments.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Section(
                title: l10n.issuePhotos,
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final url in r.attachments)
                      InkWell(
                        borderRadius: AppRadius.md12,
                        onTap: () => showFullScreenImage(context, url),
                        child: ClipRRect(
                          borderRadius: AppRadius.md12,
                          child: Image.network(
                            url,
                            width: 104,
                            height: 104,
                            fit: BoxFit.cover,
                            loadingBuilder: (_, child, progress) =>
                                progress == null
                                ? child
                                : const SizedBox(
                                    width: 104,
                                    height: 104,
                                    child: Center(child: AppLoader(size: 24)),
                                  ),
                            errorBuilder: (_, __, ___) => Container(
                              width: 104,
                              height: 104,
                              color: context.themeCard,
                              child: Icon(
                                Icons.broken_image_rounded,
                                color: context.themeTextMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (r.appVersion.isNotEmpty || r.platform.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                [
                  if (r.platform.isNotEmpty) r.platform,
                  if (r.appVersion.isNotEmpty) 'v${r.appVersion}',
                ].join(' · '),
                style: AppTypography.caption(color: context.themeTextMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _footer(BuildContext context, IssueReport r) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        10 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: context.themeBackground,
        border: Border(top: BorderSide(color: context.themeBorder)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: AppButton(
            label: r.isOpen ? l10n.enquiryMarkResolved : l10n.enquiryReopen,
            icon: r.isOpen ? Icons.check_circle_rounded : Icons.undo_rounded,
            variant: r.isOpen
                ? AppButtonVariant.primary
                : AppButtonVariant.secondary,
            isLoading: _saving,
            onPressed: _saving ? null : () => _toggle(r),
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.open});
  final bool open;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: open ? context.themePendingSoft : context.themeSuccessSoft,
        borderRadius: AppRadius.pill,
      ),
      child: Text(
        open ? l10n.enquiriesOpen : l10n.enquiriesResolved,
        style: AppTypography.labelSmall(
          color: open ? context.themePendingText : context.themeSuccessText,
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: context.themeCard,
      borderRadius: AppRadius.forCard,
      border: Border.all(color: context.themeBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: AppTypography.labelMedium(color: context.themeTextSecondary),
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}
