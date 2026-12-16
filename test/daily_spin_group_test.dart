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

  test('only admin-manual categories expose a draw action', () async {
    final spin = DailySpinService(firestore: db);
    expect(
      await spin.canSpin(
        branchId: 'b1',
        group: LeaderboardGroup.trade,
        date: _today,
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
    expect((await spin.settings(branchId: 'b1')).professional.minEligible, 5);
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
