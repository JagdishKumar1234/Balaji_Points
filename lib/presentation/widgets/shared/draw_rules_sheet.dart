import 'package:flutter/material.dart';

import 'package:balaji_points/core/design/app_colors.dart';
import 'package:balaji_points/core/design/app_radius.dart';
import 'package:balaji_points/core/design/app_typography.dart';
import 'package:balaji_points/l10n/app_localizations.dart';

/// The official rules of the daily lucky draw (Daily Buy Daily Win), shown
/// to members. App Store rule 5.3 asks for the rules inside the app and for
/// the line that Apple is not a sponsor.
Future<void> showDrawRulesSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => const DrawRulesSheet(),
  );
}

class DrawRulesSheet extends StatelessWidget {
  const DrawRulesSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final rules = [
      (Icons.how_to_reg_rounded, l10n.drawRulesWho),
      (Icons.casino_rounded, l10n.drawRulesHow),
      (Icons.handyman_rounded, l10n.drawRulesPrize),
      (Icons.campaign_rounded, l10n.drawRulesResults),
      (Icons.storefront_rounded, l10n.drawRulesClaim),
    ];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          maxWidth: 640,
        ),
        child: SingleChildScrollView(
          key: const ValueKey('draw-rules-sheet'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.drawRulesTitle,
                style: AppTypography.h5(color: context.themeTextPrimary),
              ),
              const SizedBox(height: 16),
              for (final (icon, text) in rules) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 20, color: AppColors.gold),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        text,
                        style: AppTypography.bodyMedium(
                          color: context.themeTextPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              Text(
                l10n.drawRulesOrganizer,
                style: AppTypography.bodySmall(
                  color: context.themeTextSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                key: const ValueKey('draw-rules-apple'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.themeSoftSurface,
                  borderRadius: AppRadius.md12,
                ),
                child: Text(
                  l10n.drawRulesApple,
                  style: AppTypography.bodySmall(
                    color: context.themeTextPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
