import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

/// Admin and super-admin screens need a real Firebase sign-in: the daily
/// spin draw, spin settings, enquiries and catalog editing are checked by
/// Cloud Functions or the security rules. A PIN login gets one from
/// `adminPinSignIn`, and an email login has one anyway. But an app that
/// opens from the saved login session can have none: the admin logged in
/// before `adminPinSignIn` existed, or it failed at that login. The app
/// then showed the admin screens while the server refused them
/// (2026-12-24: "permission-denied" on the Spin screen).
class AdminSignInCheck {
  AdminSignInCheck({FirebaseAuth? auth}) : _auth = auth;

  final FirebaseAuth? _auth;

  static bool isAdminRole(String? role) {
    final r = role?.trim().toLowerCase();
    return r == 'admin' || r == 'super_admin';
  }

  /// Whether a saved session for [role] must log in again because no
  /// Firebase user is signed in. Members are never sent back: their screens
  /// do not need a Firebase sign-in.
  static bool needsFreshLogin({
    required String? role,
    required String? firebaseUid,
  }) => isAdminRole(role) && (firebaseUid == null || firebaseUid.isEmpty);

  /// The signed-in Firebase uid once the saved sign-in has been restored, or
  /// null when nobody is signed in. On the web the saved sign-in is restored
  /// asynchronously, so this waits for the first auth event.
  ///
  /// Throws [TimeoutException] (or any Firebase error) when that cannot be
  /// told; callers then keep the session as it is.
  Future<String?> restoredUid({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final auth = _auth ?? FirebaseAuth.instance;
    final current = auth.currentUser;
    if (current != null) return current.uid;
    final user = await auth.authStateChanges().first.timeout(timeout);
    return user?.uid;
  }

  /// Whether [error] from a Cloud Function or Firestore means the admin has
  /// to log in again. `unauthenticated` always does. `permission-denied`
  /// does only when nobody is signed in: when signed in it is the server's
  /// own answer (such as another branch's draw), so show that instead.
  static bool needsLoginAgain(Object error, {required bool signedIn}) {
    if (error is! FirebaseException) return false;
    if (error.code == 'unauthenticated') return true;
    return error.code == 'permission-denied' && !signedIn;
  }
}
