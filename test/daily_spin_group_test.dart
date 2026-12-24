import 'package:balaji_points/core/points/leaderboard_group.dart';
import 'package:balaji_points/services/spin/daily_spin_service.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

const _today = '2026-11-13';

Future<FakeFirebaseFirestore> _seed() async {
  final db = FakeFirebaseFirestore();
  Future<void> user(
    String id,
    String? role,
    String branch, {
    bool verified = true,
    String? status,
  }) => db.collection('users').doc(id).set({
    'firstName': id.toUpperCase(),
    'role': ?role,
    'branchId': branch,
    'profile_verified': verified,
    'status': ?status,
  });
  await user('c1', 'carpenter', 'b1');
  await user('i1', 'interior_designer', 'b1');
  await user('old', null, 'b1');
  await user('a1', 'architect', 'b1');
  await user('e1', 'engineer', 'b1');
  await user('pend', 'carpenter', 'b1', verified: false);
  await user('del', 'carpenter', 'b1', status: 'deleted');
  await user('c9', 'carpenter', 'b2');
  await user('quiet', 'carpenter', 'b1'); // no bill today

  var n = 0;
  Future<void> bill(
    String who,
    String branch,
    num amount, {
    String status = 'approved',
    String date = _today,
  }) => db.collection('bills').doc('bill${n++}').set({
    'carpenterId': who,
    'branchId': branch,
    'amount': amount,
    'status': status,
    'approvedDate': date,
  });
  await bill('c1', 'b1', 10000);
  await bill('c1', 'b1', 5000);
  await bill('i1', 'b1', 20000);
  await bill('old', 'b1', 1000);
  await bill('a1', 'b1', 50000);
  await bill('e1', 'b1', 25000);
  await bill('pend', 'b1', 99999);
  await bill('del', 'b1', 99999);
  await bill('c9', 'b2', 99999);
  await bill('quiet', 'b1', 99999, status: 'pending');
  await bill('quiet', 'b1', 99999, date: '2026-11-12');
  return db;
}

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async => db = await _seed());

  test(
    'group 1 qualifies only its own approved members with a bill today',
    () async {
      final list = await DailySpinService(
        firestore: db,
      ).eligible(branchId: 'b1', group: LeaderboardGroup.trade, date: _today);
      expect(list.map((c) => c.userId), ['i1', 'c1', 'old']);
      final c1 = list.firstWhere((c) => c.userId == 'c1');
      expect(c1.todaySales, 15000);
      expect(c1.billsCount, 2);
    },
  );

  test('group 2 qualifies only architects and engineers', () async {
    final list = await DailySpinService(firestore: db).eligible(
      branchId: 'b1',
      group: LeaderboardGroup.professional,
      date: _today,
    );
    expect(list.map((c) => c.userId), ['a1', 'e1']);
  });

  test('no branch → nobody', () async {
    final list = await DailySpinService(
      firestore: db,
    ).eligible(branchId: '', group: LeaderboardGroup.trade, date: _today);
    expect(list, isEmpty);
  });

  test('after the draw time only admin-manual groups can be drawn', () async {
    final spin = DailySpinService(firestore: db);
    final afterDraw = DateTime.utc(2026, 11, 13, 16, 30); // 22:00 India
    expect(
      await spin.canSpin(
        branchId: 'b1',
        group: LeaderboardGroup.trade,
        date: _today,
        now: afterDraw,
      ),
      isFalse,
      reason: 'trade draws are automatic by default',
    );
    expect(
      await spin.canSpin(
        branchId: 'b1',
        group: LeaderboardGroup.professional,
        date: _today,
      ),
      isTrue,
      reason: 'admin can run the category to record a minimum-threshold skip',
    );
    expect(
      (await spin.settings(branchId: 'b1')).professional.minEligible,
      3,
      reason: 'every branch starts with minimum 3',
    );
  });

  test(
    'an automatic group can be drawn by hand only before its time',
    () async {
      final spin = DailySpinService(firestore: db);
      // 21:29 and 21:30 in India on _today (a Friday).
      final before = DateTime.utc(2026, 11, 13, 15, 59);
      final at = DateTime.utc(2026, 11, 13, 16, 0);
      expect(DailySpinService.isBeforeDrawTime('21:30', now: before), isTrue);
      expect(DailySpinService.isBeforeDrawTime('21:30', now: at), isFalse);
      expect(
        await spin.canSpin(
          branchId: 'b1',
          group: LeaderboardGroup.trade,
          date: _today,
          now: before,
        ),
        isTrue,
        reason: 'trade is automatic by default: an early spin is allowed',
      );
      expect(
        await spin.canSpin(
          branchId: 'b1',
          group: LeaderboardGroup.trade,
          date: _today,
          now: at,
        ),
        isFalse,
        reason: 'from the draw time the server draws it',
      );
    },
  );

  test('each branch has its own rules', () async {
    await db.doc('spin_settings/b1').set({
      'spinTime': '20:00',
      'trade': {'enabled': false, 'mode': 'manual', 'minEligible': 7},
    });
    final spin = DailySpinService(firestore: db);
    expect((await spin.settings(branchId: 'b1')).trade.minEligible, 7);
    expect((await spin.settings(branchId: 'b2')).trade.minEligible, 3);
    expect(
      await spin.canSpin(
        branchId: 'b1',
        group: LeaderboardGroup.trade,
        date: _today,
      ),
      isFalse,
      reason: 'switched off in b1 only',
    );
    await db.doc('spin_settings/b1').delete();
  });

  test('manual draw can record a skip when nobody is qualified', () async {
    final spin = DailySpinService(firestore: db);
    expect(
      await spin.canSpin(
        branchId: 'b2',
        group: LeaderboardGroup.professional,
        date: _today,
      ),
      isTrue,
    );
  });
}
