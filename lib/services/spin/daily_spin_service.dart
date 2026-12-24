import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import 'package:balaji_points/core/firebase/app_firestore.dart';
import 'package:balaji_points/core/points/leaderboard_group.dart';
import 'package:balaji_points/core/utils/points_utils.dart';
import 'package:balaji_points/services/branch/daily_winner_scope.dart';

/// A member who may win today's draw for their group.
class SpinCandidate {
  const SpinCandidate({
    required this.userId,
    required this.name,
    required this.role,
    required this.billsCount,
    required this.todaySales,
    required this.todayPoints,
    this.phone,
    this.profileImage,
  });

  final String userId;
  final String name;
  final String role;
  final String? phone;
  final String? profileImage;

  /// Bills approved today.
  final int billsCount;

  /// ₹ total of the bills approved today.
  final double todaySales;
  final double todayPoints;
}

/// Today's draw result. Rewards remain unconfigured.
class SpinWin {
  const SpinWin({required this.winner});
  final SpinCandidate winner;
}

class SpinCategorySettings {
  const SpinCategorySettings({
    required this.enabled,
    required this.mode,
    required this.minEligible,
  });

  final bool enabled;
  final String mode;
  final int minEligible;

  bool get isManual => mode == 'manual';

  factory SpinCategorySettings.fromMap(
    Map<String, dynamic>? data, {
    required bool defaultEnabled,
    required String defaultMode,
  }) {
    final map = data ?? const <String, dynamic>{};
    final minimum = map['minEligible'];
    return SpinCategorySettings(
      enabled: map['enabled'] is bool ? map['enabled'] as bool : defaultEnabled,
      mode: map['mode'] == 'manual' ? 'manual' : defaultMode,
      minEligible: minimum is int && minimum > 0 ? minimum : 3,
    );
  }

  Map<String, dynamic> toMap() => {
    'enabled': enabled,
    'mode': mode,
    'minEligible': minEligible,
  };
}

class DailySpinSettings {
  const DailySpinSettings({
    required this.spinTime,
    required this.trade,
    required this.professional,
  });

  final String spinTime;
  final SpinCategorySettings trade;
  final SpinCategorySettings professional;

  factory DailySpinSettings.fromMap(Map<String, dynamic>? data) {
    final map = data ?? const <String, dynamic>{};
    final time = map['spinTime'];
    return DailySpinSettings(
      spinTime:
          time is String &&
              RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').hasMatch(time)
          ? time
          : '21:30',
      trade: SpinCategorySettings.fromMap(
        map['trade'] as Map<String, dynamic>?,
        defaultEnabled: true,
        defaultMode: 'automatic',
      ),
      professional: SpinCategorySettings.fromMap(
        map['professional'] as Map<String, dynamic>?,
        defaultEnabled: true,
        defaultMode: 'manual',
      ),
    );
  }

  Map<String, dynamic> toMap() => {
    'spinTime': spinTime,
    'trade': trade.toMap(),
    'professional': professional.toMap(),
  };
}

/// Daily eligibility and server-authoritative branch/category draws.
class DailySpinService {
  DailySpinService({FirebaseFirestore? firestore, FirebaseFunctions? functions})
    : _firestore = firestore ?? appFirestore,
      _functions = functions;

  final FirebaseFirestore _firestore;
  final FirebaseFunctions? _functions;

  FirebaseFunctions get _callableFunctions =>
      _functions ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  /// A branch's spin rules: draw time, and each group's on/off,
  /// automatic/manual and minimum. Its admin sets them; until then every
  /// branch has the same defaults (minimum 3).
  Future<DailySpinSettings> settings({required String? branchId}) async {
    final branch = branchId?.trim() ?? '';
    if (branch.isEmpty) return DailySpinSettings.fromMap(null);
    final doc = await _firestore.collection('spin_settings').doc(branch).get();
    return DailySpinSettings.fromMap(doc.data());
  }

  /// Saves [branchId]'s rules (its own admin only; checked by the server).
  Future<void> saveSettings({
    required String branchId,
    required DailySpinSettings settings,
  }) async {
    await _callableFunctions.httpsCallable('updateDailySpinSettings').call({
      'branchId': branchId,
      'settings': settings.toMap(),
    });
  }

  /// Whether the India clock is still before [spinTime] (`HH:mm`): an
  /// automatic group may be drawn by hand until then.
  static bool isBeforeDrawTime(String spinTime, {DateTime? now}) {
    final india = (now ?? DateTime.now()).toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    final parts = spinTime.split(':');
    final draw =
        (int.tryParse(parts.first) ?? 0) * 60 +
        (parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
    return india.hour * 60 + india.minute < draw;
  }

  /// Approved members of [group] in [branchId] with ≥1 bill approved on
  /// [date] (`YYYY-MM-DD`), highest sales first.
  Future<List<SpinCandidate>> eligible({
    required String? branchId,
    required LeaderboardGroup group,
    required String date,
  }) async {
    final branch = branchId?.trim() ?? '';
    if (branch.isEmpty) return const [];

    final bills = await _firestore
        .collection('bills')
        .where('branchId', isEqualTo: branch)
        .where('status', isEqualTo: 'approved')
        .where('approvedDate', isEqualTo: date)
        .get();

    final sales = <String, double>{};
    final points = <String, double>{};
    final counts = <String, int>{};
    for (final doc in bills.docs) {
      final d = doc.data();
      if ((d['branchId'] as String? ?? '') != branch) continue;
      // Bills store the member as `carpenterId`; `userId` is only on very
      // old records.
      final id = ((d['carpenterId'] ?? d['userId']) as String? ?? '').trim();
      if (id.isEmpty) continue;
      sales[id] =
          (sales[id] ?? 0) +
          PointsUtils.asDouble(d['amount'] ?? d['totalAmount']);
      points[id] =
          (points[id] ?? 0) +
          PointsUtils.asDouble(d['pointsEarned'] ?? d['points']);
      counts[id] = (counts[id] ?? 0) + 1;
    }

    final candidates = <SpinCandidate>[];
    for (final id in counts.keys) {
      final user = await _firestore.collection('users').doc(id).get();
      final u = user.data();
      if (u == null) continue;
      if ((u['branchId'] as String? ?? '').trim() != branch) continue;
      if (!MemberFilter.isActiveMemberOf(u, group)) continue;
      final first = (u['firstName'] as String? ?? '').trim();
      final last = (u['lastName'] as String? ?? '').trim();
      final name = '$first $last'.trim();
      candidates.add(
        SpinCandidate(
          userId: id,
          name: name.isEmpty
              ? ((u['displayName'] as String?)?.trim() ?? 'Member')
              : name,
          role: (u['role'] as String? ?? '').trim().toLowerCase(),
          phone: u['phone'] as String?,
          profileImage: u['profileImage'] as String?,
          billsCount: counts[id]!,
          todaySales: sales[id] ?? 0,
          todayPoints: points[id] ?? 0,
        ),
      );
    }
    candidates.sort((a, b) {
      final bySales = b.todaySales.compareTo(a.todaySales);
      return bySales != 0 ? bySales : a.name.compareTo(b.name);
    });
    return candidates;
  }

  /// This branch's winner record for [group] on [date], or null.
  Future<Map<String, dynamic>?> winnerOn({
    required String? branchId,
    required LeaderboardGroup group,
    required String date,
  }) async {
    final branch = branchId?.trim() ?? '';
    if (branch.isEmpty) return null;
    final doc = await _firestore
        .collection('daily_winners')
        .doc(DailyWinnerScope.docId(branch, group, date))
        .get();
    final data = doc.data();
    return DailyWinnerScope.belongsTo(data, branch, group: group) ? data : null;
  }

  /// One draw per branch, per group, per calendar day. A manual group can
  /// be drawn any time; an automatic one by hand only before its draw time.
  Future<bool> canSpin({
    required String? branchId,
    required LeaderboardGroup group,
    required String date,
    DateTime? now,
  }) async {
    final branch = branchId?.trim() ?? '';
    if (branch.isEmpty || _isSunday(date)) return false;
    final dailySettings = await settings(branchId: branch);
    final category = group == LeaderboardGroup.trade
        ? dailySettings.trade
        : dailySettings.professional;
    if (!category.enabled) return false;
    if (!category.isManual &&
        !isBeforeDrawTime(dailySettings.spinTime, now: now)) {
      return false;
    }
    if (await winnerOn(branchId: branch, group: group, date: date) != null) {
      return false;
    }
    return true;
  }

  /// Asks the server to select and save one qualified member for [group].
  Future<SpinWin?> spin({
    required String branchId,
    required LeaderboardGroup group,
    required String date,
  }) async {
    final response = await _callableFunctions
        .httpsCallable('conductDailySpin')
        .call({'branchId': branchId, 'group': group.id, 'date': date});
    final data = Map<String, dynamic>.from(response.data as Map);
    if (data['status'] != 'completed') return null;
    final winner = Map<String, dynamic>.from(data['winner'] as Map);
    return SpinWin(
      winner: SpinCandidate(
        userId: winner['carpenterId'] as String,
        name: winner['carpenterName'] as String,
        role: winner['role'] as String? ?? '',
        billsCount: winner['billsCount'] as int? ?? 0,
        todaySales: PointsUtils.asDouble(winner['todaySales']),
        todayPoints: 0,
        profileImage: winner['carpenterPhoto'] as String?,
      ),
    );
  }

  bool _isSunday(String date) {
    final parsed = DateTime.tryParse(date);
    return parsed != null && parsed.weekday == DateTime.sunday;
  }
}
