/// Which offers are shown. Every branch shows the same offers: an offer has
/// no branch, and only the super admin adds or changes them (enforced in
/// firestore.rules). A record left with a branch from an older app version
/// is never shown, so no branch can show something the others do not.
class OfferVisibility {
  OfferVisibility._();

  /// Whether [data] is a shared offer (one with no branch).
  static bool isShared(Map<String, dynamic>? data) =>
      data != null && (data['branchId'] as String? ?? '').trim().isEmpty;

  /// The order offers are shown in, the same for admins and members: by the
  /// super admin's chosen `sortOrder` (lowest first); offers without one
  /// follow, newest first.
  static int compare(Map<String, dynamic> a, Map<String, dynamic> b) {
    final ao = a['sortOrder'] as num?;
    final bo = b['sortOrder'] as num?;
    if (ao != null || bo != null) {
      if (ao == null) return 1;
      if (bo == null) return -1;
      if (ao != bo) return ao.compareTo(bo);
    }
    final at = a['createdAt'];
    final bt = b['createdAt'];
    if (at == null && bt == null) return 0;
    if (at == null) return 1;
    if (bt == null) return -1;
    return (bt as dynamic).compareTo(at as dynamic) as int;
  }
}
