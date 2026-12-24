import 'dart:math' as math;

import 'package:balaji_points/core/design/app_colors.dart';
import 'package:balaji_points/core/design/app_radius.dart';
import 'package:balaji_points/core/design/app_typography.dart';
import 'package:balaji_points/core/firebase/app_firestore.dart';
import 'package:balaji_points/core/points/leaderboard_group.dart';
import 'package:balaji_points/l10n/app_localizations.dart';
import 'package:balaji_points/presentation/widgets/shared/app_loader.dart';
import 'package:balaji_points/presentation/widgets/shared/group_labels.dart';
import 'package:balaji_points/services/auth/admin_sign_in_check.dart';
import 'package:balaji_points/services/branch/current_branch_service.dart';
import 'package:balaji_points/services/branch/daily_winner_scope.dart';
import 'package:balaji_points/services/spin/daily_spin_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase_auth;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'todays_eligible_carpenters.dart';

/// Admin Daily Spin: pick a group, spin the prize wheel, see today's
/// winner, who qualifies today and this month's winners. Only the admin
/// spins; members see the result.
class DailySpinManagement extends StatefulWidget {
  const DailySpinManagement({super.key});

  @override
  State<DailySpinManagement> createState() => _DailySpinManagementState();
}

class _DailySpinManagementState extends State<DailySpinManagement>
    with SingleTickerProviderStateMixin {
  final _spin = DailySpinService();

  /// Each role group has its own draw, once a day.
  LeaderboardGroup _group = LeaderboardGroup.trade;
  bool _isSpinning = false;

  late final AnimationController _wheel = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );
  double _from = 0;
  double _to = 0;
  late Future<bool> _canSpin = _canSpinToday();

  static String get _today => DailyWinnerScope.indiaDayKey();

  double get _angle =>
      _from + (_to - _from) * Curves.easeOutCubic.transform(_wheel.value);

  @override
  void dispose() {
    _wheel.dispose();
    super.dispose();
  }

  Future<bool> _canSpinToday() => _spin.canSpin(
    branchId: CurrentBranchService.adminBranchId,
    group: _group,
    date: _today,
  );

  void _selectGroup(LeaderboardGroup g) => setState(() {
    _group = g;
    _canSpin = _canSpinToday();
  });

  Future<void> _animateDraw() async {
    _from = _angle;
    _to = _from + 8 * math.pi;
    _wheel.reset();
    await _wheel.forward().orCancel.catchError((_) {});
  }

  Future<void> _openSettings() async {
    final l10n = AppLocalizations.of(context)!;
    final branchId = CurrentBranchService.adminBranchId?.trim() ?? '';
    if (branchId.isEmpty) {
      _snack(l10n.spinSelectBranchSettings);
      return;
    }
    try {
      final current = await _spin.settings(branchId: branchId);
      if (!mounted) return;
      final updated = await showDialog<DailySpinSettings>(
        context: context,
        builder: (_) => _SpinSettingsDialog(initial: current),
      );
      if (updated == null) return;
      await _spin.saveSettings(branchId: branchId, settings: updated);
      if (mounted) {
        setState(() => _canSpin = _canSpinToday());
        _snack(l10n.spinSettingsSaved);
      }
    } catch (e) {
      if (mounted) _snack(_errorText(e), color: AppColors.error);
    }
  }

  /// The message for a failed spin or settings call. When the server refused
  /// because the admin has no Firebase sign-in, asks them to log in again
  /// instead of showing "permission-denied".
  String _errorText(Object error) {
    final l10n = AppLocalizations.of(context)!;
    bool signedIn;
    try {
      signedIn = firebase_auth.FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      signedIn = false;
    }
    return AdminSignInCheck.needsLoginAgain(error, signedIn: signedIn)
        ? l10n.sessionExpired
        : l10n.error2(error.toString());
  }

  void _snack(String text, {Color? color, IconData? icon}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, color: AppColors.white),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Text(text, style: const TextStyle(color: AppColors.white)),
            ),
          ],
        ),
        backgroundColor: color ?? AppColors.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.md12),
      ),
    );
  }

  Future<void> _spinWheel() async {
    final l10n = AppLocalizations.of(context)!;
    if (!await _canSpinToday()) {
      _snack(l10n.spinGroupDoneToday, icon: Icons.schedule_rounded);
      setState(() => _canSpin = Future.value(false));
      return;
    }
    if (!mounted) return;
    setState(() => _isSpinning = true);

    try {
      final win = await _spin.spin(
        branchId: CurrentBranchService.adminBranchId ?? '',
        group: _group,
        date: _today,
      );
      if (!mounted) return;
      if (win == null) {
        final settings = await _spin.settings(
          branchId: CurrentBranchService.adminBranchId,
        );
        final minimum = _group == LeaderboardGroup.trade
            ? settings.trade.minEligible
            : settings.professional.minEligible;
        _snack(
          l10n.spinMinimumNotMet('$minimum'),
          icon: Icons.info_outline_rounded,
        );
        return;
      }
      await _animateDraw();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => _WinDialog(win: win),
      );
    } catch (e) {
      if (mounted) _snack(_errorText(e), color: AppColors.error);
    } finally {
      if (mounted) {
        setState(() {
          _isSpinning = false;
          _canSpin = _canSpinToday();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.themeBackground,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _GroupSwitch(
            group: _group,
            enabled: !_isSpinning,
            onChanged: _selectGroup,
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const ValueKey('admin-spin-settings'),
              onPressed: _isSpinning ? null : _openSettings,
              icon: const Icon(Icons.settings_rounded, size: 18),
              label: Text(AppLocalizations.of(context)!.spinSettingsAction),
            ),
          ),
          const SizedBox(height: 14),
          _wheelCard(),
          // Hidden while the wheel turns, so the result is not spoiled.
          if (!_isSpinning) ...[
            const SizedBox(height: 14),
            _TodaysWinner(group: _group, date: _today),
          ],
          const SizedBox(height: 14),
          TodaysEligibleCarpenters(
            key: ValueKey(_group),
            group: _group,
            date: _today,
          ),
          const SizedBox(height: 14),
          _MonthWinners(group: _group),
        ],
      ),
    );
  }

  Widget _wheelCard() {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      key: const ValueKey('admin-spin-card'),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.primary, AppColors.primaryLight],
        ),
        borderRadius: AppRadius.all24,
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withValues(alpha: 0.18),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
      child: Column(
        children: [
          Text(
            l10n.spinWheelTitle,
            textAlign: TextAlign.center,
            style: AppTypography.section(
              color: AppColors.gold,
            ).copyWith(fontSize: 22, letterSpacing: 0.5),
          ),
          const SizedBox(height: 2),
          Text(
            l10n.spinWheelSubtitle,
            textAlign: TextAlign.center,
            style: AppTypography.bodyMedium().copyWith(
              color: AppColors.white.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 16),
          AnimatedBuilder(
            animation: _wheel,
            builder: (_, __) => Transform.rotate(
              angle: _angle,
              child: Container(
                width: math.min(MediaQuery.sizeOf(context).width - 72, 280),
                height: math.min(MediaQuery.sizeOf(context).width - 72, 280),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const SweepGradient(
                    colors: [
                      AppColors.gold,
                      AppColors.primaryLight,
                      AppColors.white,
                      AppColors.primary,
                      AppColors.gold,
                    ],
                  ),
                  border: Border.all(color: AppColors.gold, width: 5),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.black.withValues(alpha: 0.22),
                      blurRadius: 16,
                    ),
                  ],
                ),
                child: Center(
                  child: Container(
                    width: 116,
                    height: 116,
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.emoji_events_rounded,
                          color: AppColors.gold,
                          size: 36,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l10n.dailySpin,
                          style: const TextStyle(
                            color: AppColors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FutureBuilder<bool>(
            future: _canSpin,
            builder: (context, snap) {
              final loading = snap.connectionState != ConnectionState.done;
              final canSpin = snap.data ?? false;
              return Column(
                children: [
                  if (!loading) _StatusChip(canSpin: canSpin),
                  const SizedBox(height: 14),
                  _spinButton(
                    enabled: canSpin && !_isSpinning && !loading,
                    label: loading
                        ? l10n.loading
                        : (_isSpinning ? l10n.spinning : l10n.spinNow),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _spinButton({required bool enabled, required String label}) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        key: const ValueKey('admin-spin-button'),
        onPressed: enabled ? _spinWheel : null,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.gold,
          foregroundColor: AppColors.primary,
          disabledBackgroundColor: AppColors.white.withValues(alpha: 0.12),
          disabledForegroundColor: AppColors.white.withValues(alpha: 0.6),
          minimumSize: const Size.fromHeight(54),
          shape: const StadiumBorder(),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_isSpinning)
              const SizedBox(
                width: 22,
                height: 22,
                child: AppLoader(color: AppColors.primary, strokeWidth: 2),
              )
            else
              const Icon(Icons.casino_rounded, size: 24),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpinSettingsDialog extends StatefulWidget {
  const _SpinSettingsDialog({required this.initial});

  final DailySpinSettings initial;

  @override
  State<_SpinSettingsDialog> createState() => _SpinSettingsDialogState();
}

class _SpinSettingsDialogState extends State<_SpinSettingsDialog> {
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
    final timeText =
        '${_spinTime.hourOfPeriod == 0 ? 12 : _spinTime.hourOfPeriod}:'
        '${_spinTime.minute.toString().padLeft(2, '0')} '
        '${_spinTime.period == DayPeriod.am ? 'AM' : 'PM'} IST';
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

/// Carpenter & Interior / Architect & Engineer.
class _GroupSwitch extends StatelessWidget {
  const _GroupSwitch({
    required this.group,
    required this.enabled,
    required this.onChanged,
  });

  final LeaderboardGroup group;
  final bool enabled;
  final ValueChanged<LeaderboardGroup> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<LeaderboardGroup>(
          segments: [
            for (final g in LeaderboardGroup.values)
              ButtonSegment(value: g, label: Text(g.shortLabel(context))),
          ],
          selected: {group},
          showSelectedIcon: false,
          onSelectionChanged: enabled ? (s) => onChanged(s.first) : null,
        ),
        const SizedBox(height: 6),
        Text(
          AppLocalizations.of(context)!.spinGroupHint,
          textAlign: TextAlign.center,
          style: AppTypography.caption(color: context.themeTextSecondary),
        ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.canSpin});
  final bool canSpin;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.1),
        borderRadius: AppRadius.pill,
        border: Border.all(
          color: canSpin
              ? AppColors.gold
              : AppColors.white.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            canSpin ? Icons.check_circle_rounded : Icons.schedule_rounded,
            color: canSpin ? AppColors.gold : AppColors.white,
            size: 18,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              canSpin ? l10n.readyToSpin : l10n.spinGroupDoneToday,
              textAlign: TextAlign.center,
              style: AppTypography.label(color: AppColors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared card frame for the sections under the wheel.
class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.title,
    required this.child,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.themeCard,
        borderRadius: AppRadius.all16,
        border: Border.all(color: context.themeBorder),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: context.themeContentColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: AppTypography.section(color: context.themeTextPrimary),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

Widget _avatar(BuildContext context, String? url, {double size = 44}) {
  final valid = url != null && url.trim().startsWith('http');
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: AppColors.primary,
      border: Border.all(color: AppColors.gold, width: 1.5),
    ),
    clipBehavior: Clip.antiAlias,
    child: valid
        ? Image.network(
            url.trim(),
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.person_rounded, color: AppColors.gold),
          )
        : const Icon(Icons.person_rounded, color: AppColors.gold),
  );
}

/// A read that failed shows [error] text in the error colour, so a refused
/// read is never mistaken for "no winners".
Widget _emptyNote(BuildContext context, String text, {bool error = false}) =>
    Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.themeSoftSurface,
        borderRadius: AppRadius.md12,
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: AppTypography.bodyMedium().copyWith(
          color: error ? context.themeError : context.themeTextSecondary,
        ),
      ),
    );

/// Today's winner of the selected group in this branch.
class _TodaysWinner extends StatelessWidget {
  const _TodaysWinner({required this.group, required this.date});
  final LeaderboardGroup group;
  final String date;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: appFirestore
          .collection('daily_prize_winners')
          .where(
            'branchId',
            isEqualTo: CurrentBranchService.adminBranchId ?? '__no_branch__',
          )
          .snapshots(),
      builder: (context, snap) {
        final winners = (snap.data?.docs ?? [])
            .map((d) => d.data())
            .where(
              (d) =>
                  DailyWinnerScope.belongsTo(
                    d,
                    CurrentBranchService.adminBranchId,
                    group: group,
                  ) &&
                  d['date'] == date,
            )
            .toList();
        return _Section(
          icon: Icons.emoji_events_rounded,
          title: l10n.spinTodayWinnerLabel,
          child: snap.connectionState == ConnectionState.waiting
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: AppLoader()),
                )
              : snap.hasError
              ? _emptyNote(context, l10n.errorLoadingData, error: true)
              : winners.isEmpty
              ? _emptyNote(context, l10n.noWinnersYetToday)
              : Column(
                  children: [
                    for (final w in winners)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: context.themeGoldSoft,
                          borderRadius: AppRadius.md12,
                          border: Border.all(color: AppColors.gold),
                        ),
                        child: Row(
                          children: [
                            _avatar(
                              context,
                              w['carpenterPhoto'] as String?,
                              size: 52,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                (w['carpenterName'] as String?)
                                            ?.trim()
                                            .isNotEmpty ==
                                        true
                                    ? w['carpenterName'] as String
                                    : l10n.unknown,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.labelLarge().copyWith(
                                  fontSize: 17,
                                  color: context.themeTextPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

/// This month's winners of the selected group, newest first.
class _MonthWinners extends StatelessWidget {
  const _MonthWinners({required this.group});
  final LeaderboardGroup group;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final now = DateTime.now();
    final firstDay = DateFormat('yyyy-MM-01').format(now);
    final locale = Localizations.localeOf(context).toString();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: appFirestore
          .collection('daily_prize_winners')
          .where(
            'branchId',
            isEqualTo: CurrentBranchService.adminBranchId ?? '__no_branch__',
          )
          .snapshots(),
      builder: (context, snap) {
        final winners = (snap.data?.docs ?? [])
            .map((d) => d.data())
            .where(
              (d) =>
                  DailyWinnerScope.belongsTo(
                    d,
                    CurrentBranchService.adminBranchId,
                    group: group,
                  ) &&
                  (d['date'] as String? ?? '').compareTo(firstDay) >= 0,
            )
            .toList();
        winners.sort(
          (a, b) => (b['date'] as String? ?? '').compareTo(
            a['date'] as String? ?? '',
          ),
        );
        return _Section(
          icon: Icons.calendar_month_rounded,
          title: l10n.spinThisMonth,
          trailing: TextButton(
            key: const ValueKey('admin-spin-full-history'),
            onPressed: () => GoRouter.of(context).push('/admin/spin-history'),
            child: Text(l10n.fullHistory),
          ),
          child: snap.connectionState == ConnectionState.waiting
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: AppLoader()),
                )
              : snap.hasError
              ? _emptyNote(context, l10n.errorLoadingData, error: true)
              : winners.isEmpty
              ? _emptyNote(context, l10n.noWinnersThisMonthYet)
              : Column(
                  children: [
                    for (final (i, w) in winners.indexed) ...[
                      if (i > 0)
                        Divider(height: 1, color: context.themeDivider),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            _DateBadge(
                              date: DateTime.tryParse(
                                w['date'] as String? ?? '',
                              ),
                              locale: locale,
                            ),
                            const SizedBox(width: 12),
                            _avatar(context, w['carpenterPhoto'] as String?),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                (w['carpenterName'] as String?)
                                            ?.trim()
                                            .isNotEmpty ==
                                        true
                                    ? w['carpenterName'] as String
                                    : l10n.unknown,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.label(
                                  color: context.themeTextPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
        );
      },
    );
  }
}

class _DateBadge extends StatelessWidget {
  const _DateBadge({required this.date, required this.locale});
  final DateTime? date;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final d = date;
    return Container(
      width: 46,
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: context.themeSoftSurface,
        borderRadius: AppRadius.sm8,
        border: Border.all(color: context.themeBorder),
      ),
      child: Column(
        children: [
          Text(
            d == null ? '–' : '${d.day}',
            style: AppTypography.section(color: context.themeTextPrimary),
          ),
          if (d != null)
            Text(
              DateFormat.MMM(locale).format(d),
              style: AppTypography.caption(color: context.themeTextSecondary),
            ),
        ],
      ),
    );
  }
}

/// Shown when the draw finishes: the winner's name only.
class _WinDialog extends StatelessWidget {
  const _WinDialog({required this.win});
  final SpinWin win;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Dialog(
      key: const ValueKey('admin-spin-win-dialog'),
      backgroundColor: AppColors.primary,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.all24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.celebration_rounded,
              color: AppColors.gold,
              size: 36,
            ),
            const SizedBox(height: 8),
            Text(
              l10n.spinTodayWinnerLabel,
              style: AppTypography.label(color: AppColors.gold),
            ),
            const SizedBox(height: 4),
            Text(
              win.winner.name,
              textAlign: TextAlign.center,
              style: AppTypography.section(
                color: AppColors.white,
              ).copyWith(fontSize: 22),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.gold,
                  foregroundColor: AppColors.primary,
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
                onPressed: () => Navigator.pop(context),
                child: Text(l10n.done),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
