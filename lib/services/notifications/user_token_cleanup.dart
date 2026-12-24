import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/logger.dart';

/// Removes the push token from each user record in [docIds] that exists, at
/// logout. Logout tries every ID the member may be stored under (Firebase
/// uid, phone number, session user ID), and most members have no record
/// under their phone number. An update there counts as creating the record,
/// which the rules refuse, so it logged a false "permission-denied" warning
/// on every member logout. Missing records are now skipped.
///
/// Returns the IDs whose token was cleared. Never throws.
Future<List<String>> clearPushTokenFromUsers(
  FirebaseFirestore db,
  Iterable<String> docIds,
) async {
  final cleared = <String>[];
  for (final docId in docIds) {
    final ref = db.collection('users').doc(docId);
    try {
      final snap = await ref.get();
      if (!snap.exists) continue;
      await ref.update({
        'fcmToken': FieldValue.delete(),
        'lastTokenUpdate': FieldValue.serverTimestamp(),
      });
      cleared.add(docId);
      AppLogger.info('🧹 FCM token cleared from users/$docId');
    } catch (e) {
      AppLogger.warning('Could not clear token from users/$docId: $e');
    }
  }
  return cleared;
}
