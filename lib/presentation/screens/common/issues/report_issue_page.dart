import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:balaji_points/core/design/app_colors.dart';
import 'package:balaji_points/core/design/app_radius.dart';
import 'package:balaji_points/core/design/app_typography.dart';
import 'package:balaji_points/core/logger.dart';
import 'package:balaji_points/core/models/issue_report.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/widgets/carpenter/home_nav_bar.dart';
import 'package:balaji_points/presentation/widgets/shared/app_button.dart';
import 'package:balaji_points/presentation/widgets/shared/app_loader.dart';
import 'package:balaji_points/presentation/widgets/shared/empty_state.dart';
import 'package:balaji_points/services/platform/enquiry_service.dart';
import 'package:balaji_points/services/platform/issue_report_service.dart';

/// Report an issue (every member role): title, category, up to three
/// photos and a description, on one screen with Submit fixed at the
/// bottom. It goes to the member's branch admin (Report issues).
class ReportIssuePage extends ConsumerStatefulWidget {
  const ReportIssuePage({super.key});

  @override
  ConsumerState<ReportIssuePage> createState() => _ReportIssuePageState();
}

class _ReportIssuePageState extends ConsumerState<ReportIssuePage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _picker = ImagePicker();
  final List<Uint8List> _photos = [];
  IssueCategory? _category;
  bool _sending = false;
  bool _sent = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _addPhoto() async {
    final l10n = AppLocalizations.of(context)!;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                Icons.photo_library_rounded,
                color: sheet.themePrimary,
              ),
              title: Text(l10n.chooseFromGallery),
              onTap: () => Navigator.pop(sheet, ImageSource.gallery),
            ),
            ListTile(
              leading: Icon(
                Icons.camera_alt_rounded,
                color: sheet.themePrimary,
              ),
              title: Text(l10n.camera),
              onTap: () => Navigator.pop(sheet, ImageSource.camera),
            ),
            ListTile(
              leading: Icon(Icons.cancel_rounded, color: sheet.themeError),
              title: Text(l10n.cancel),
              onTap: () => Navigator.pop(sheet),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    try {
      final image = await _picker.pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );
      if (image == null) return;
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      setState(() {
        if (_photos.length < IssueReport.maxAttachments) _photos.add(bytes);
      });
    } catch (e) {
      AppLogger.error('Issue photo pick failed', e);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.errorWithDetails('$e')),
          backgroundColor: context.themeError,
        ),
      );
    }
  }

  Future<void> _submit(EnquirySender sender) async {
    final l10n = AppLocalizations.of(context)!;
    if (!(_form.currentState?.validate() ?? false)) return;
    final messenger = ScaffoldMessenger.of(context);
    final errorColor = context.themeError;
    setState(() => _sending = true);
    try {
      var version = '';
      try {
        version = (await PackageInfo.fromPlatform()).version;
      } catch (_) {}
      await ref
          .read(issueReportServiceProvider)
          .submit(
            sender: sender,
            title: _title.text,
            category: _category!,
            description: _description.text,
            photos: List.of(_photos),
            appVersion: version,
          );
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      AppLogger.error('Issue report failed', e);
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.issueSendFailed),
          backgroundColor: errorColor,
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _reset() => setState(() {
    _sent = false;
    _category = null;
    _photos.clear();
    _title.clear();
    _description.clear();
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final sender = ref.watch(enquirySenderProvider).asData?.value;
    final canSend = sender != null && sender.isMember && !_sent;

    return Scaffold(
      backgroundColor: context.themeBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeNavBar(
            title: l10n.reportIssue,
            showLogo: false,
            showProfileButton: false,
            showBackButton: true,
            onBackTap: () => context.canPop() ? context.pop() : context.go('/'),
          ),
          Expanded(
            child: sender == null
                ? const Center(child: AppLoader())
                : !sender.isMember
                ? Center(
                    child: EmptyState(
                      icon: Icons.lock_outline_rounded,
                      title: l10n.issueLoginRequired,
                    ),
                  )
                : CustomScrollView(
                    slivers: [
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            12,
                            16,
                            12 +
                                (_sent
                                    ? MediaQuery.paddingOf(context).bottom
                                    : 0),
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 560),
                              child: _sent
                                  ? _Sent(
                                      branchName: sender.branchName,
                                      onAnother: _reset,
                                    )
                                  : _formBody(context),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          if (canSend) _footer(context, sender),
        ],
      ),
    );
  }

  Widget _formBody(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _title,
            maxLength: IssueReport.titleMax,
            textCapitalization: TextCapitalization.sentences,
            validator: (v) => (v ?? '').trim().length < IssueReport.titleMin
                ? l10n.issueTitleRequired
                : null,
            decoration: _decoration(
              context,
              label: l10n.issueTitleLabel,
              hint: l10n.issueTitleHint,
            ).copyWith(prefixIcon: const Icon(Icons.title_rounded, size: 20)),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.issueCategoryLabel,
            style: AppTypography.labelLarge(color: context.themeTextPrimary),
          ),
          const SizedBox(height: 8),
          FormField<IssueCategory>(
            validator: (_) =>
                _category == null ? l10n.issueCategoryRequired : null,
            builder: (field) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final c in IssueCategory.values)
                      Builder(
                        builder: (_) {
                          final on = _category == c;
                          return ChoiceChip(
                            label: Text(issueCategoryLabel(l10n, c)),
                            selected: on,
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            selectedColor: context.themePrimary,
                            backgroundColor: context.themeCard,
                            side: BorderSide(
                              color: on
                                  ? context.themePrimary
                                  : field.hasError
                                  ? context.themeError
                                  : context.themeBorder,
                            ),
                            labelStyle: AppTypography.labelMedium(
                              color: on
                                  ? context.themeOnPrimary
                                  : context.themeTextPrimary,
                            ),
                            onSelected: (_) {
                              setState(() => _category = c);
                              field.didChange(c);
                            },
                          );
                        },
                      ),
                  ],
                ),
                if (field.hasError)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 4),
                    child: Text(
                      field.errorText!,
                      style: AppTypography.caption(color: context.themeError),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            l10n.issueAttachmentsLabel(IssueReport.maxAttachments),
            style: AppTypography.labelLarge(color: context.themeTextPrimary),
          ),
          const SizedBox(height: 8),
          _PhotoRow(
            photos: _photos,
            onAdd: _photos.length < IssueReport.maxAttachments
                ? _addPhoto
                : null,
            onRemove: (i) => setState(() => _photos.removeAt(i)),
          ),
          const SizedBox(height: 14),
          // Takes the space left, so Submit sits at the bottom.
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 110),
              child: TextFormField(
                controller: _description,
                expands: true,
                maxLines: null,
                minLines: null,
                maxLength: IssueReport.descriptionMax,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                textAlignVertical: TextAlignVertical.top,
                validator: (v) =>
                    (v ?? '').trim().length < IssueReport.descriptionMin
                    ? l10n.issueDescriptionTooShort
                    : null,
                decoration: _decoration(
                  context,
                  label: l10n.issueDescriptionLabel,
                  hint: l10n.issueDescriptionHint,
                ).copyWith(alignLabelWithHint: true),
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _decoration(
    BuildContext context, {
    required String label,
    required String hint,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    counterText: '',
    isDense: true,
    filled: true,
    fillColor: context.themeCard,
    border: OutlineInputBorder(borderRadius: AppRadius.md12),
  );

  /// Submit stays fixed at the bottom (above the keyboard too).
  Widget _footer(BuildContext context, EnquirySender sender) {
    final l10n = AppLocalizations.of(context)!;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        10 + (keyboardOpen ? 0 : MediaQuery.paddingOf(context).bottom),
      ),
      decoration: BoxDecoration(
        color: context.themeBackground,
        border: Border(top: BorderSide(color: context.themeBorder)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: AppButton(
            label: l10n.issueSubmit,
            icon: Icons.send_rounded,
            isLoading: _sending,
            onPressed: _sending ? null : () => _submit(sender),
          ),
        ),
      ),
    );
  }
}

/// Picked photos as small tiles (tap × to remove) and an Add photo tile.
class _PhotoRow extends StatelessWidget {
  const _PhotoRow({
    required this.photos,
    required this.onAdd,
    required this.onRemove,
  });

  final List<Uint8List> photos;
  final VoidCallback? onAdd;
  final void Function(int index) onRemove;

  static const _size = 72.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final (i, bytes) in photos.indexed)
          Stack(
            clipBehavior: Clip.none,
            children: [
              ClipRRect(
                borderRadius: AppRadius.md12,
                child: Image.memory(
                  bytes,
                  width: _size,
                  height: _size,
                  fit: BoxFit.cover,
                ),
              ),
              Positioned(
                top: -6,
                right: -6,
                child: Material(
                  color: context.themeError,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => onRemove(i),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        Icons.close_rounded,
                        size: 14,
                        semanticLabel: l10n.cancel,
                        color: AppColors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (onAdd != null)
          Material(
            color: context.themeCard,
            shape: RoundedRectangleBorder(
              borderRadius: AppRadius.md12,
              side: BorderSide(color: context.themeBorder),
            ),
            child: InkWell(
              borderRadius: AppRadius.md12,
              onTap: onAdd,
              child: SizedBox(
                width: _size,
                height: _size,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.add_a_photo_rounded,
                      color: context.themePrimary,
                      size: 22,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.issueAddPhoto,
                      style: AppTypography.caption(
                        color: context.themeTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Sent extends StatelessWidget {
  const _Sent({required this.branchName, required this.onAnother});
  final String branchName;
  final VoidCallback onAnother;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.themeGoldSoft,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.check_rounded,
            size: 36,
            color: context.themePrimary,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          l10n.issueSentTitle,
          style: AppTypography.h5(color: context.themeTextPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          branchName.isNotEmpty
              ? l10n.issueSentBranch(branchName)
              : l10n.issueSentBody,
          textAlign: TextAlign.center,
          style: AppTypography.bodyMedium(color: context.themeTextSecondary),
        ),
        const SizedBox(height: 20),
        AppButton(
          label: l10n.done,
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
        ),
        TextButton(onPressed: onAnother, child: Text(l10n.issueReportAnother)),
      ],
    );
  }
}

/// Category name in the current language (also used by the admin screens).
String issueCategoryLabel(AppLocalizations l10n, IssueCategory c) =>
    switch (c) {
      IssueCategory.appProblem => l10n.issueCategoryAppProblem,
      IssueCategory.pointsBills => l10n.issueCategoryPointsBills,
      IssueCategory.spinOffers => l10n.issueCategorySpinOffers,
      IssueCategory.account => l10n.issueCategoryAccount,
      IssueCategory.product => l10n.issueCategoryProduct,
      IssueCategory.other => l10n.issueCategoryOther,
    };
