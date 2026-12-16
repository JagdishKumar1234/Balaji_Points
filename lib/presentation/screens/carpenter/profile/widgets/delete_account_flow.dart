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
import 'package:balaji_points/services/auth/account_approval_service.dart'
    show AccountGate;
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

/// Delete my account on the waiting / rejected screen (App Store rule
/// 5.1.1(v): an account made in the app can be deleted in the app, even
/// before the branch approves it). Nobody is signed in there, so the person
/// confirms with the password (email sign-up) or PIN they just used.
Future<void> deleteUnapprovedAccountFlow(
  BuildContext context,
  WidgetRef ref,
  AccountGate gate,
) async {
  if (!gate.canDelete) return;
  final usesPin = gate.pinPhone.isNotEmpty;
  final l10n = AppLocalizations.of(context)!;
  final secret = await showDialog<String>(
    context: context,
    builder: (_) => DeleteAccountDialog(
      askPin: usesPin,
      askPassword: !usesPin,
      body: gate.isRejected ? null : l10n.deleteAccountPendingBody,
    ),
  );
  if (secret == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final errorColor = context.themeError;
  String? error;
  await ref.withLoader(() async {
    try {
      await MemberAccountService().deleteUnapprovedAccount(
        email: usesPin ? null : gate.email,
        password: usesPin ? null : secret,
        phone: usesPin ? gate.pinPhone : null,
        pin: usesPin ? secret : null,
      );
    } on FirebaseAuthException catch (e) {
      error = switch (e.code) {
        'wrong-password' ||
        'invalid-credential' ||
        'invalid-login-credentials' => l10n.deleteAccountWrongPassword,
        'too-many-requests' => l10n.deleteAccountTooManyTries,
        _ => l10n.deleteAccountFailed,
      };
      return;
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
    router.go('/login');
  }, message: l10n.deleteAccountDeleting);

  messenger.showSnackBar(
    SnackBar(
      content: Text(error ?? l10n.deleteAccountDone),
      backgroundColor: error == null ? null : errorColor,
    ),
  );
}

/// Yes/No confirmation. Pops the PIN or password typed (or '' when neither
/// is asked), or null for No.
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({
    super.key,
    required this.askPin,
    this.askPassword = false,
    this.body,
  });

  final bool askPin;

  /// Asks for the account's password (email members on the waiting screen).
  final bool askPassword;

  /// Replaces the default "This permanently deletes…" text.
  final String? body;

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _pin = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _pin.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _ready =>
      (!widget.askPin || _pin.text.trim().length == 4) &&
      (!widget.askPassword || _password.text.isNotEmpty);

  // Passwords are sent exactly as typed; PINs without spaces.
  String get _typed =>
      widget.askPassword ? _password.text : _pin.text.trim();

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
              widget.body ?? l10n.deleteAccountBody,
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
            if (widget.askPassword) ...[
              const SizedBox(height: 16),
              AppTextField(
                key: const ValueKey('delete-account-password'),
                controller: _password,
                label: l10n.deleteAccountPasswordLabel,
                hint: l10n.hintPassword,
                prefixIcon: Icons.lock_outline_rounded,
                obscureText: true,
                keyboardType: TextInputType.visiblePassword,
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
                        ? () => Navigator.of(context).pop(_typed)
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
