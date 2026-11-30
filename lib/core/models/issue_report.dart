import 'package:cloud_firestore/cloud_firestore.dart';

/// What a reported issue is about. Ids are stored in Firestore and checked
/// by the security rules, so never rename one.
enum IssueCategory {
  appProblem('app_problem'),
  pointsBills('points_bills'),
  spinOffers('spin_offers'),
  account('account'),
  product('product'),
  other('other');

  const IssueCategory(this.id);
  final String id;

  static IssueCategory fromId(String? id) => IssueCategory.values.firstWhere(
    (c) => c.id == id,
    orElse: () => IssueCategory.other,
  );
}

enum IssueStatus {
  open('new'),
  resolved('resolved');

  const IssueStatus(this.id);
  final String id;

  static IssueStatus fromId(String? id) =>
      id == 'resolved' ? IssueStatus.resolved : IssueStatus.open;
}

/// Firestore: `issue_reports/{id}`. A member (any of the member roles)
/// reports it; their branch admin reads it and marks it resolved.
class IssueReport {
  const IssueReport({
    required this.id,
    required this.title,
    required this.category,
    required this.description,
    required this.name,
    required this.phone,
    this.attachments = const [],
    this.status = IssueStatus.open,
    this.userId,
    this.branchId,
    this.branchName = '',
    this.role,
    this.platform = '',
    this.appVersion = '',
    this.createdAt,
    this.resolvedAt,
  });

  /// Photos a member may attach to one report.
  static const maxAttachments = 3;
  static const titleMin = 3;
  static const titleMax = 80;
  static const descriptionMin = 10;
  static const descriptionMax = 1000;

  final String id;
  final String title;
  final IssueCategory category;
  final String description;
  final String name;
  final String phone;

  /// Download URLs of the attached photos.
  final List<String> attachments;
  final IssueStatus status;
  final String? userId;
  final String? branchId;
  final String branchName;
  final String? role;
  final String platform;
  final String appVersion;
  final DateTime? createdAt;
  final DateTime? resolvedAt;

  bool get isOpen => status == IssueStatus.open;

  factory IssueReport.fromMap(String id, Map<String, dynamic> d) => IssueReport(
    id: id,
    title: (d['title'] as String? ?? '').trim(),
    category: IssueCategory.fromId(d['category'] as String?),
    description: (d['description'] as String? ?? '').trim(),
    name: (d['name'] as String? ?? '').trim(),
    phone: (d['phone'] as String? ?? '').trim(),
    attachments: [
      for (final a in (d['attachments'] as List? ?? const []))
        if (a is String && a.isNotEmpty) a,
    ],
    status: IssueStatus.fromId(d['status'] as String?),
    userId: d['userId'] as String?,
    branchId: d['branchId'] as String?,
    branchName: d['branchName'] as String? ?? '',
    role: d['role'] as String?,
    platform: d['platform'] as String? ?? '',
    appVersion: d['appVersion'] as String? ?? '',
    createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    resolvedAt: (d['resolvedAt'] as Timestamp?)?.toDate(),
  );

  factory IssueReport.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) =>
      IssueReport.fromMap(d.id, d.data() ?? const {});
}
