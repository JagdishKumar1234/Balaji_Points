import 'package:balaji_points/core/design/app_colors.dart';
import 'package:balaji_points/core/design/app_radius.dart';
import 'package:balaji_points/core/design/app_typography.dart';
import 'package:balaji_points/core/points/leaderboard_group.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/widgets/shared/app_loader.dart';
import 'package:balaji_points/presentation/widgets/shared/group_labels.dart';
import 'package:balaji_points/services/spin/daily_spin_service.dart';
import 'package:flutter/material.dart';

/// "9:30 PM IST" for a stored "21:30".
String spinTimeLabel(String hhmm) {
  final parts = hhmm.split(':');
  final hour = int.tryParse(parts.first) ?? 21;
  final minute = parts.length > 1 ? parts[1].padLeft(2, '0') : '00';
  final h12 = hour % 12 == 0 ? 12 : hour % 12;
  return '$h12:$minute ${hour < 12 ? 'AM' : 'PM'} IST';
}

/// The spin rules every branch follows, one line each: draw time, then each
/// group's mode and minimum (or Off).
class SpinRulesSummary extends StatelessWidget {
  const SpinRulesSummary({super.key, required this.settings});

  final DailySpinSettings settings;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    String rule(SpinCategorySettings c) => !c.enabled
        ? l10n.spinCategoryOff
        : l10n.spinRuleLine(
            c.isManual ? l10n.spinModeManual : l10n.spinModeAutomatic,
            '${c.minEligible}',
          );
    Widget line(IconData icon, String label, [String? value]) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: context.themeContentColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value == null ? label : '$label: ',
                    style: value == null
                        ? null
                        : const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (value != null) TextSpan(text: value),
                ],
              ),
              style: AppTypography.bodyMedium(),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line(
          Icons.schedule_rounded,
          l10n.spinAutomaticDrawTime(spinTimeLabel(settings.spinTime)),
        ),
        line(
          Icons.handyman_rounded,
          LeaderboardGroup.trade.shortLabel(context),
          rule(settings.trade),
        ),
        line(
          Icons.architecture_rounded,
          LeaderboardGroup.professional.shortLabel(context),
          rule(settings.professional),
        ),
      ],
    );
  }
}

/// This branch's spin rules on the admin Spin screen, with Edit. Each
/// branch admin sets their own branch's rules.
class BranchSpinRulesCard extends StatelessWidget {
  const BranchSpinRulesCard({
    super.key,
    required this.rules,
    required this.onEdit,
    this.busy = false,
  });

  /// The branch's rules, loaded by the Spin screen.
  final Future<DailySpinSettings> rules;

  /// Opens the editor with the current rules.
  final ValueChanged<DailySpinSettings> onEdit;

  /// Saving: Edit shows a loader and is disabled.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      key: const ValueKey('admin-spin-rules'),
      decoration: BoxDecoration(
        color: context.themeCard,
        borderRadius: AppRadius.all16,
        border: Border.all(color: context.themeBorder),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
      child: FutureBuilder<DailySpinSettings>(
        future: rules,
        builder: (context, snap) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.rule_rounded, color: context.themeContentColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.spinRules,
                      style: AppTypography.section(
                        color: context.themeTextPrimary,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('admin-spin-settings'),
                    onPressed: busy || !snap.hasData
                        ? null
                        : () => onEdit(snap.data!),
                    icon: busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: AppLoader(strokeWidth: 2),
                          )
                        : const Icon(Icons.edit_rounded, size: 18),
                    label: Text(l10n.edit),
                  ),
                ],
              ),
              Text(
                l10n.spinRulesBranchNote,
                style: AppTypography.bodySmall().copyWith(
                  color: context.themeTextSecondary,
                ),
              ),
              if (snap.hasError)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    l10n.errorLoadingData,
                    style: AppTypography.bodyMedium().copyWith(
                      color: context.themeError,
                    ),
                  ),
                )
              else if (!snap.hasData)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Center(child: AppLoader(size: 22)),
                )
              else
                SpinRulesSummary(settings: snap.data!),
            ],
          );
        },
      ),
    );
  }
}

/// Edits one branch's spin rules (that branch's admin). Returns the new
/// rules, or null when cancelled.
class SpinSettingsDialog extends StatefulWidget {
  const SpinSettingsDialog({super.key, required this.initial});

  final DailySpinSettings initial;

  @override
  State<SpinSettingsDialog> createState() => _SpinSettingsDialogState();
}

class _SpinSettingsDialogState extends State<SpinSettingsDialog> {
  late final TextEditingController _tradeMinimum;
  late final TextEditingController _professionalMinimum;
  late TimeOfDay _spinTime;
  late bool _tradeEnabled;
  late bool _professionalEnabled;
  late String _tradeMode;
  late String _professionalMode;
  String? _error;

  @override
  void initState() {
    super.initState();
    final time = widget.initial.spinTime.split(':');
    _spinTime = TimeOfDay(hour: int.parse(time[0]), minute: int.parse(time[1]));
    _tradeEnabled = widget.initial.trade.enabled;
    _professionalEnabled = widget.initial.professional.enabled;
    _tradeMode = widget.initial.trade.mode;
    _professionalMode = widget.initial.professional.mode;
    _tradeMinimum = TextEditingController(
      text: '${widget.initial.trade.minEligible}',
    );
    _professionalMinimum = TextEditingController(
      text: '${widget.initial.professional.minEligible}',
    );
  }

  @override
  void dispose() {
    _tradeMinimum.dispose();
    _professionalMinimum.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _spinTime,
    );
    if (picked == null) return;
    var minute = ((picked.minute / 5).round() * 5);
    var hour = picked.hour;
    if (minute == 60) {
      minute = 0;
      hour = (hour + 1) % 24;
    }
    setState(() {
      _spinTime = TimeOfDay(hour: hour, minute: minute);
      _error = null;
    });
  }

  int? _minimum(TextEditingController controller) =>
      int.tryParse(controller.text.trim());

  void _save() {
    final l10n = AppLocalizations.of(context)!;
    final tradeMinimum = _minimum(_tradeMinimum);
    final professionalMinimum = _minimum(_professionalMinimum);
    if (tradeMinimum == null ||
        professionalMinimum == null ||
        tradeMinimum < 1 ||
        professionalMinimum < 1 ||
        tradeMinimum > 1000 ||
        professionalMinimum > 1000) {
      setState(() => _error = l10n.spinMinimumError);
      return;
    }
    final hh = _spinTime.hour.toString().padLeft(2, '0');
    final mm = _spinTime.minute.toString().padLeft(2, '0');
    Navigator.pop(
      context,
      DailySpinSettings(
        spinTime: '$hh:$mm',
        trade: SpinCategorySettings(
          enabled: _tradeEnabled,
          mode: _tradeMode,
          minEligible: tradeMinimum,
        ),
        professional: SpinCategorySettings(
          enabled: _professionalEnabled,
          mode: _professionalMode,
          minEligible: professionalMinimum,
        ),
      ),
    );
  }

  Widget _categorySettings({
    required String title,
    required bool enabled,
    required ValueChanged<bool> onEnabledChanged,
    required String mode,
    required ValueChanged<String?> onModeChanged,
    required TextEditingController minimum,
  }) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          value: enabled,
          onChanged: onEnabledChanged,
        ),
        DropdownButtonFormField<String>(
          initialValue: mode,
          decoration: InputDecoration(labelText: l10n.spinDrawMode),
          items: [
            DropdownMenuItem(
              value: 'automatic',
              child: Text(l10n.spinModeAutomatic),
            ),
            DropdownMenuItem(value: 'manual', child: Text(l10n.spinModeManual)),
          ],
          onChanged: onModeChanged,
        ),
        const SizedBox(height: 10),
        TextField(
          controller: minimum,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: l10n.spinMinimumEligibleUsers,
            hintText: l10n.spinMinimumEligibleHint,
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final timeText = spinTimeLabel(
      '${_spinTime.hour.toString().padLeft(2, '0')}:'
      '${_spinTime.minute.toString().padLeft(2, '0')}',
    );
    return AlertDialog(
      title: Text(l10n.spinSettingsTitle),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: _pickTime,
                icon: const Icon(Icons.schedule_rounded),
                label: Text(l10n.spinAutomaticDrawTime(timeText)),
              ),
              const SizedBox(height: 16),
              _categorySettings(
                title: LeaderboardGroup.trade.shortLabel(context),
                enabled: _tradeEnabled,
                onEnabledChanged: (value) =>
                    setState(() => _tradeEnabled = value),
                mode: _tradeMode,
                onModeChanged: (value) {
                  if (value != null) setState(() => _tradeMode = value);
                },
                minimum: _tradeMinimum,
              ),
              const Divider(height: 28),
              _categorySettings(
                title: LeaderboardGroup.professional.shortLabel(context),
                enabled: _professionalEnabled,
                onEnabledChanged: (value) =>
                    setState(() => _professionalEnabled = value),
                mode: _professionalMode,
                onModeChanged: (value) {
                  if (value != null) {
                    setState(() => _professionalMode = value);
                  }
                },
                minimum: _professionalMinimum,
              ),
              const SizedBox(height: 12),
              Text(l10n.spinRewardNotConfigured),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.save)),
      ],
    );
  }
}
