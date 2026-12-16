import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:balaji_points/core/points/leaderboard_group.dart';

class BranchUserCounts {
  const BranchUserCounts({
    required this.branchName,
    required this.carpenters,
    required this.interiorDesigners,
    required this.engineers,
    required this.architects,
    required this.branchAdmins,
    required this.iosUsers,
    required this.androidUsers,
  });

  final String branchName;
  final int carpenters;
  final int interiorDesigners;
  final int engineers;
  final int architects;
  final int branchAdmins;
  final int iosUsers;
  final int androidUsers;
}

class SuperAdminBranchSummary {
  const SuperAdminBranchSummary({required this.branches, required this.total});

  final List<BranchUserCounts> branches;
  final BranchUserCounts total;

  factory SuperAdminBranchSummary.fromDocuments({
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> branches,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> users,
  }) {
    final countsByBranch = <String, _MutableBranchUserCounts>{
      for (final branch in branches)
        branch.id: _MutableBranchUserCounts(
          branchName: _branchName(branch.data(), branch.id),
        ),
    };

    for (final user in users) {
      final data = user.data();
      if (data['active'] == false ||
          data['migratedToUid'] != null ||
          data['status'] == 'deleted') {
        continue;
      }

      final branchId = (data['branchId'] as String? ?? '').trim();
      final counts = countsByBranch[branchId];
      if (counts == null) continue;

      final role = (data['role'] as String? ?? '').trim().toLowerCase();
      if (role == 'admin') {
        counts.branchAdmins++;
      } else if (MemberFilter.isActiveMember(data)) {
        switch (role) {
          case '':
          case 'carpenter':
            counts.carpenters++;
          case 'interior_designer':
            counts.interiorDesigners++;
          case 'engineer':
            counts.engineers++;
          case 'architect':
            counts.architects++;
        }
      } else {
        continue;
      }

      final platform = (data['platform'] as String? ?? '').toLowerCase();
      if (platform == 'ios') {
        counts.iosUsers++;
      } else if (platform == 'android') {
        counts.androidUsers++;
      }
    }

    final branchCounts = countsByBranch.values
        .map((counts) => counts.toImmutable())
        .toList();
    return SuperAdminBranchSummary(
      branches: branchCounts,
      total: _MutableBranchUserCounts.sum(branchCounts).toImmutable(),
    );
  }

  static String _branchName(Map<String, dynamic> data, String fallback) {
    final shortName = (data['shortName'] as String? ?? '').trim();
    return shortName.isNotEmpty
        ? shortName
        : (data['name'] as String? ?? fallback);
  }
}

class _MutableBranchUserCounts {
  _MutableBranchUserCounts({required this.branchName});

  final String branchName;
  int carpenters = 0;
  int interiorDesigners = 0;
  int engineers = 0;
  int architects = 0;
  int branchAdmins = 0;
  int iosUsers = 0;
  int androidUsers = 0;

  static _MutableBranchUserCounts sum(List<BranchUserCounts> branches) {
    final total = _MutableBranchUserCounts(branchName: '');
    for (final branch in branches) {
      total.carpenters += branch.carpenters;
      total.interiorDesigners += branch.interiorDesigners;
      total.engineers += branch.engineers;
      total.architects += branch.architects;
      total.branchAdmins += branch.branchAdmins;
      total.iosUsers += branch.iosUsers;
      total.androidUsers += branch.androidUsers;
    }
    return total;
  }

  BranchUserCounts toImmutable() => BranchUserCounts(
    branchName: branchName,
    carpenters: carpenters,
    interiorDesigners: interiorDesigners,
    engineers: engineers,
    architects: architects,
    branchAdmins: branchAdmins,
    iosUsers: iosUsers,
    androidUsers: androidUsers,
  );
}
