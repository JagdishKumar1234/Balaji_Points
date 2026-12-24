import 'package:balaji_points/core/models/enquiry.dart';
import 'package:balaji_points/core/models/issue_report.dart';
import 'package:balaji_points/services/branch/current_branch_service.dart';
import 'package:balaji_points/services/notifications/user_token_cleanup.dart';
import 'package:balaji_points/services/platform/enquiry_service.dart';
import 'package:balaji_points/services/platform/issue_report_service.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeEnquiryService implements EnquiryService {
  final asked = <String?>[];
  @override
  Stream<List<Enquiry>> watch({String? branchId}) {
    asked.add(branchId);
    return Stream.value(const <Enquiry>[]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeIssueReportService implements IssueReportService {
  final asked = <String>[];
  @override
  Stream<List<IssueReport>> watch({required String branchId}) {
    asked.add(branchId);
    return Stream.value(const <IssueReport>[]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // ── Admin dashboard badges (2026-12-24: permission-denied at admin login
  //    for enquiries/issue_reports with branchId == "__no_branch__") ───────
  group('admin badge queries before the branch is known', () {
    late _FakeEnquiryService enquiries;
    late _FakeIssueReportService issues;
    late ProviderContainer container;

    setUp(() {
      enquiries = _FakeEnquiryService();
      issues = _FakeIssueReportService();
      container = ProviderContainer(
        overrides: [
          firebaseSignedInProvider.overrideWithBuild((ref, notifier) => true),
          enquiryServiceProvider.overrideWithValue(enquiries),
          issueReportServiceProvider.overrideWithValue(issues),
        ],
      );
      addTearDown(container.dispose);
    });

    test('the placeholder branch is never queried', () async {
      const none = CurrentBranchService.noBranch;
      container.listen(enquiriesProvider(none), (_, __) {});
      container.listen(issueReportsProvider(none), (_, __) {});
      expect(await container.read(enquiriesProvider(none).future), isEmpty);
      expect(await container.read(issueReportsProvider(none).future), isEmpty);
      expect(enquiries.asked, isEmpty);
      expect(issues.asked, isEmpty);
    });

    test('the real branch is queried once known', () async {
      container.listen(enquiriesProvider('erode_main'), (_, __) {});
      container.listen(issueReportsProvider('erode_main'), (_, __) {});
      await container.read(enquiriesProvider('erode_main').future);
      await container.read(issueReportsProvider('erode_main').future);
      expect(enquiries.asked, ['erode_main']);
      expect(issues.asked, ['erode_main']);
    });

    test('super admin guest inbox (no branch) is still queried', () async {
      container.listen(enquiriesProvider(null), (_, __) {});
      await container.read(enquiriesProvider(null).future);
      expect(enquiries.asked, [null]);
    });

    test('adminEnquiriesKey falls back to the placeholder', () {
      CurrentBranchService.setAdminBranch(null);
      expect(adminEnquiriesKey(), CurrentBranchService.noBranch);
      CurrentBranchService.setAdminBranch('erode_main');
      expect(adminEnquiriesKey(), 'erode_main');
      CurrentBranchService.setAdminBranch(null);
    });
  });

  // ── Logout push-token cleanup (2026-12-24: false permission-denied
  //    warning for users/<phone>, which most members do not have) ─────────
  group('clearPushTokenFromUsers', () {
    test('clears the member record and skips IDs with no record', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('users/member1').set({
        'phone': '9000000001',
        'role': 'carpenter',
        'fcmToken': 'token-1',
      });

      final cleared = await clearPushTokenFromUsers(db, [
        '9000000001', // phone: no record under it
        'member1', // the real record
      ]);

      expect(cleared, ['member1']);
      final member = (await db.doc('users/member1').get()).data()!;
      expect(member.containsKey('fcmToken'), isFalse);
      expect(member['lastTokenUpdate'], isNotNull);
      expect(member['phone'], '9000000001');
      // The phone-number ID was not created as an empty record.
      expect((await db.doc('users/9000000001').get()).exists, isFalse);
    });

    test('no records at all: nothing created, nothing thrown', () async {
      final db = FakeFirebaseFirestore();
      expect(await clearPushTokenFromUsers(db, ['a', 'b']), isEmpty);
      expect((await db.collection('users').get()).docs, isEmpty);
    });

    test(
      'clears every existing record (uid and phone IDs both exist)',
      () async {
        final db = FakeFirebaseFirestore();
        for (final id in ['uid1', '9000000002']) {
          await db.doc('users/$id').set({
            'phone': '9000000002',
            'fcmToken': 't',
          });
        }
        expect(await clearPushTokenFromUsers(db, ['uid1', '9000000002']), [
          'uid1',
          '9000000002',
        ]);
      },
    );
  });
}
