import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:balaji_points/core/design/app_colors.dart';
import 'package:balaji_points/core/design/app_radius.dart';
import 'package:balaji_points/core/design/app_spacing.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/home_page.dart'
    show memberSessionCleanup;
import 'package:balaji_points/presentation/widgets/shared/app_button.dart';
import 'package:balaji_points/presentation/widgets/shared/app_text.dart';
import 'package:balaji_points/presentation/widgets/shared/app_text_field.dart';
import 'package:balaji_points/providers/loading_provider.dart';
import 'package:balaji_points/services/auth/session_service.dart';
import 'package:balaji_points/services/user/member_account_service.dart';

/// Profile → Delete my account (App Store rule 5.1.1(v)). Asks Yes/No (and
/// the PIN, for PIN members), deletes the account on the server, then signs
/// out like a logout.
Future<void> deleteMyAccountFlow(BuildContext context, WidgetRef ref) async {
  final session = SessionService();
  final phone = await session.getPhoneNumber();
  final pinHash = await session.getPinHash();
  final usesPin = (phone ?? '').isNotEmpty && (pinHash ?? '').isNotEmpty;
  if (!context.mounted) return;

  final pin = await showDialog<String>(
    context: context,
    builder: (_) => DeleteAccountDialog(askPin: usesPin),
  );
  if (pin == null || !context.mounted) return;

  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final errorColor = context.themeError;
  String? error;
  await ref.withLoader(() async {
    try {
      await MemberAccountService().deleteMyAccount(
        phone: usesPin ? phone : null,
        pin: usesPin ? pin : null,
      );
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'permission-denied' && usesPin) {
        error = l10n.deleteAccountWrongPin;
      } else if (e.code == 'resource-exhausted') {
        error = l10n.deleteAccountLocked;
      } else {
        error = l10n.deleteAccountFailed;
      }
      return;
    } catch (_) {
      error = l10n.deleteAccountFailed;
      return;
    }
    // Gone on the server: clear this phone like a logout. A failure here
    // must not keep the member on a screen of an account that is gone.
    try {
      await memberSessionCleanup(ref);
    } catch (_) {}
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    router.go('/login');
  }, message: l10n.deleteAccountDeleting);

  messenger.showSnackBar(
    SnackBar(
      content: Text(error ?? l10n.deleteAccountDone),
      backgroundColor: error == null ? null : errorColor,
    ),
  );
}

/// Yes/No confirmation. Pops the PIN typed (or '' when no PIN is asked),
/// or null for No.
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key, required this.askPin});

  final bool askPin;

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _pin = TextEditingController();

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  bool get _ready => !widget.askPin || _pin.text.trim().length == 4;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Dialog(
      key: const ValueKey('delete-account-dialog'),
      shape: RoundedRectangleBorder(borderRadius: AppRadius.all24),
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 32),
      backgroundColor: Theme.of(context).colorScheme.surface,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 28, 28, 20),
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
                Icons.delete_forever_rounded,
                color: context.themeError,
                size: 26,
              ),
            ),
            const SizedBox(height: 20),
            AppText.h4(l10n.deleteAccountTitle, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.sm),
            AppText.body(
              l10n.deleteAccountBody,
              textAlign: TextAlign.center,
              color: context.themeTextPrimary.withValues(alpha: 0.75),
            ),
            if (widget.askPin) ...[
              const SizedBox(height: 16),
              AppTextField.pin(
                key: const ValueKey('delete-account-pin'),
                controller: _pin,
                label: l10n.deleteAccountPinLabel,
                onChanged: (_) => setState(() {}),
              ),
            ],
            const SizedBox(height: AppSpacing.sectionGap),
            Row(
              children: [
                Expanded(
                  child: AppButton.outline(
                    label: l10n.no,
                    onPressed: () => Navigator.of(context).pop(),
                    verticalPadding: 12,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppButton(
                    key: const ValueKey('delete-account-yes'),
                    label: l10n.deleteAccountConfirm,
                    onPressed: _ready
                        ? () => Navigator.of(context).pop(_pin.text.trim())
                        : null,
                    variant: AppButtonVariant.danger,
                    verticalPadding: 12,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
