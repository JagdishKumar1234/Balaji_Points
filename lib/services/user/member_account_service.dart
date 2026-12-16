import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Admin actions on a member account that must run on the server.
class MemberAccountService {
  MemberAccountService({FirebaseFunctions? functions})
    : _functionsOverride = functions;

  final FirebaseFunctions? _functionsOverride;

  FirebaseFunctions get _functions =>
      _functionsOverride ??
      FirebaseFunctions.instanceFor(region: 'us-central1');

  /// Permanently deletes the member `users/{userId}` with their points,
  /// history, bills, offer redemptions and sign-in. Only the admin of the
  /// member's branch (or the super admin) may do this; the server checks.
  Future<void> deleteMember(String userId) async {
    await _functions
        .httpsCallable(
          'deleteMemberAccount',
          options: HttpsCallableOptions(timeout: const Duration(minutes: 2)),
        )
        .call({'userId': userId});
  }

  /// The signed-in member deletes their own account and everything stored
  /// for it (App Store rule 5.1.1(v)). A PIN member sends [phone] and [pin],
  /// checked on the server (five wrong PINs lock the phone for 15 minutes);
  /// an email or Google member is known by their sign-in and sends neither.
  Future<void> deleteMyAccount({String? phone, String? pin}) async {
    await _functions
        .httpsCallable(
          'deleteMyAccount',
          options: HttpsCallableOptions(timeout: const Duration(minutes: 2)),
        )
        .call(<String, dynamic>{
          if (phone != null && pin != null) ...{'phone': phone, 'pin': pin},
        });
  }

  /// Delete my account from the waiting / rejected screen, where nobody is
  /// signed in. An email member confirms with [email] and [password]: they
  /// are signed in just for the call and signed out again whatever happens.
  /// A PIN member sends [phone] and [pin], checked on the server.
  /// Wrong passwords throw [FirebaseAuthException]; wrong PINs throw
  /// [FirebaseFunctionsException] like [deleteMyAccount].
  Future<void> deleteUnapprovedAccount({
    String? email,
    String? password,
    String? phone,
    String? pin,
    FirebaseAuth? auth,
  }) async {
    if (phone != null && pin != null) {
      await deleteMyAccount(phone: phone, pin: pin);
      return;
    }
    final firebaseAuth = auth ?? FirebaseAuth.instance;
    await firebaseAuth.signInWithEmailAndPassword(
      email: (email ?? '').trim(),
      // Passwords are case- and space-sensitive: sent exactly as typed.
      password: password ?? '',
    );
    try {
      await deleteMyAccount();
    } finally {
      try {
        await firebaseAuth.signOut();
      } catch (_) {}
    }
  }

  /// Moves the member `users/{userId}` to [branchId] and/or [role] (one of
  /// the four member roles). A new role recalculates every bill at that
  /// role's rate; a new branch moves points, history and bills with the
  /// member. Only the member's own branch admin may do this (not the super
  /// admin); the server checks.
  Future<MemberChangeResult> changeBranchRole({
    required String userId,
    required String branchId,
    required String role,
  }) async {
    final result = await _functions
        .httpsCallable(
          'changeMemberBranchRole',
          options: HttpsCallableOptions(timeout: const Duration(minutes: 2)),
        )
        .call({'userId': userId, 'branchId': branchId, 'role': role});
    return MemberChangeResult.fromMap(
      Map<String, dynamic>.from(result.data as Map? ?? const {}),
    );
  }

  /// A short, readable reason for a failed call.
  static String errorText(Object e) {
    if (e is FirebaseFunctionsException) {
      return e.message?.trim().isNotEmpty == true ? e.message! : e.code;
    }
    return '$e';
  }
}

/// What `changeMemberBranchRole` changed.
class MemberChangeResult {
  const MemberChangeResult({
    required this.branchChanged,
    required this.roleChanged,
    required this.billsRecalculated,
    this.totalPoints,
  });

  factory MemberChangeResult.fromMap(Map<String, dynamic> m) =>
      MemberChangeResult(
        branchChanged: m['branchChanged'] == true,
        roleChanged: m['roleChanged'] == true,
        billsRecalculated: (m['billsRecalculated'] as num?)?.toInt() ?? 0,
        totalPoints: (m['totalPoints'] as num?)?.toDouble(),
      );

  final bool branchChanged;
  final bool roleChanged;
  final int billsRecalculated;

  /// New total when the role changed (points recalculated), else null.
  final double? totalPoints;
}
