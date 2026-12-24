import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/firebase/app_firestore.dart';
import '../../core/logger.dart';
import '../../core/models/issue_report.dart';
import '../branch/current_branch_service.dart';
import 'enquiry_service.dart';
import 'image_compress_service.dart';

/// "Report an issue": a member sends a title, category, description and up
/// to [IssueReport.maxAttachments] photos; their branch admin sees it under
/// Report issues and marks it resolved. Members log in with a PIN (no
/// Firebase sign-in), so the Firestore rules check every field instead.
class IssueReportService {
  IssueReportService({FirebaseFirestore? db, FirebaseStorage? storage})
    : _db = db ?? appFirestore,
      _storageOverride = storage;

  final FirebaseFirestore _db;
  final FirebaseStorage? _storageOverride;
  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('issue_reports');

  /// Photos are uploaded first (named after the report), then the report is
  /// written with their URLs, so the admin never sees a report whose photos
  /// are still missing.
  Future<void> submit({
    required EnquirySender sender,
    required String title,
    required IssueCategory category,
    required String description,
    List<Uint8List> photos = const [],
    String appVersion = '',
  }) async {
    if (!sender.isMember) {
      throw StateError('Only a logged-in member can report an issue.');
    }
    final doc = _col.doc();
    final urls = <String>[];
    for (final (i, photo) in photos.take(IssueReport.maxAttachments).indexed) {
      urls.add(await _upload(photo, '${doc.id}_$i.jpg'));
    }
    await doc.set({
      'title': title.trim(),
      'category': category.id,
      'description': description.trim(),
      'attachments': urls,
      'name': sender.name.trim(),
      'phone': tenDigits(sender.phone),
      'userId': sender.userId,
      'branchId': sender.branchId,
      if (sender.branchName.isNotEmpty) 'branchName': sender.branchName,
      'role': sender.role,
      'status': IssueStatus.open.id,
      'createdAt': FieldValue.serverTimestamp(),
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      if (appVersion.isNotEmpty) 'appVersion': appVersion,
    });
  }

  /// Digits only, last 10 ("+91 96006 09121" -> "9600609121").
  @visibleForTesting
  static String tenDigits(String phone) {
    final d = phone.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  Future<String> _upload(Uint8List photo, String fileName) async {
    final ref = _storage.ref().child('issue_attachments/$fileName');
    final bytes = await ImageCompressService.compress(photo);
    AppLogger.info(
      'Uploading issue photo issue_attachments/$fileName '
      '(${(bytes.length / 1024).round()} KB)',
    );
    final task = await ref.putData(
      bytes,
      SettableMetadata(contentType: 'image/jpeg'),
    );
    return task.ref.getDownloadURL();
  }

  // ── Admin side ───────────────────────────────────────────────────────────

  /// One branch's reports, newest first (sorted on the phone, so no index
  /// is needed).
  Stream<List<IssueReport>> watch({required String branchId}) => _col
      .where('branchId', isEqualTo: branchId)
      .snapshots()
      .map(
        (s) => s.docs.map(IssueReport.fromDoc).toList()
          ..sort(
            (a, b) => (b.createdAt ?? DateTime(9999)).compareTo(
              a.createdAt ?? DateTime(9999),
            ),
          ),
      );

  Future<void> setResolved(IssueReport r, bool resolved) =>
      _col.doc(r.id).update({
        'status': resolved ? IssueStatus.resolved.id : IssueStatus.open.id,
        'resolvedAt': resolved
            ? FieldValue.serverTimestamp()
            : FieldValue.delete(),
        'resolvedBy': resolved
            ? FirebaseAuth.instance.currentUser?.uid ?? ''
            : FieldValue.delete(),
      });
}

final issueReportServiceProvider = Provider<IssueReportService>(
  (ref) => IssueReportService(),
);

/// A branch admin's issue reports ([adminEnquiriesKey] is the branch).
/// Kept for the session, like the enquiries, so the dashboard count and the
/// Report issues screen share one live list.
final issueReportsProvider = StreamProvider.family<List<IssueReport>, String>((
  ref,
  branchId,
) {
  // Only a Firebase-signed-in admin may read them (see the rules).
  if (!ref.watch(firebaseSignedInProvider)) {
    return Stream.error(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );
  }
  // The admin's branch is not known yet: nothing to show, and asking would
  // only be refused.
  if (branchId == CurrentBranchService.noBranch) {
    return Stream.value(const <IssueReport>[]);
  }
  return ref.watch(issueReportServiceProvider).watch(branchId: branchId);
}, retry: (_, __) => null);
