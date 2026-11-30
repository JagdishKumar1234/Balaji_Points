import 'package:balaji_points/config/routes.dart';
import 'package:balaji_points/core/models/issue_report.dart';
import 'package:balaji_points/services/platform/issue_report_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads a stored issue report', () {
    final r = IssueReport.fromMap('i1', {
      'title': ' Spin not working ',
      'category': 'spin_offers',
      'description': 'The wheel stops and no prize is shown',
      'attachments': ['https://a/1.jpg', '', 42, 'https://a/2.jpg'],
      'name': 'Ravi',
      'phone': '9876543210',
      'branchId': 'b1',
      'role': 'engineer',
      'status': 'new',
      'createdAt': Timestamp.fromDate(DateTime(2026, 11, 30, 10)),
    });
    expect(r.title, 'Spin not working');
    expect(r.category, IssueCategory.spinOffers);
    expect(r.attachments, ['https://a/1.jpg', 'https://a/2.jpg']);
    expect(r.isOpen, isTrue);
    expect(r.createdAt, DateTime(2026, 11, 30, 10));
  });

  test('unknown category and status fall back safely', () {
    final r = IssueReport.fromMap('i2', {
      'category': 'x',
      'status': 'resolved',
    });
    expect(r.category, IssueCategory.other);
    expect(r.isOpen, isFalse);
    expect(r.attachments, isEmpty);
  });

  test('category ids match the Firestore rules list', () {
    expect(IssueCategory.values.map((c) => c.id), [
      'app_problem',
      'points_bills',
      'spin_offers',
      'account',
      'product',
      'other',
    ]);
  });

  test('phone is saved as the last 10 digits', () {
    expect(IssueReportService.tenDigits('+91 96006-09121'), '9600609121');
    expect(IssueReportService.tenDigits('9600609121'), '9600609121');
    expect(IssueReportService.tenDigits(''), '');
  });

  test('members can open Report an issue; admin screens stay closed', () {
    for (final role in [
      'carpenter',
      'architect',
      'engineer',
      'interior_designer',
    ]) {
      expect(redirectForRole('/report-issue', role), isNull);
    }
  });
}
