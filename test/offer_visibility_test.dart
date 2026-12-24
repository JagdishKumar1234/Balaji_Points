import 'dart:io';

import 'package:balaji_points/services/platform/offer_visibility.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every branch shows the same offers: an offer has no branch, and only the
/// super admin adds or changes them.
void main() {
  group('shown in every branch', () {
    test('an offer with no branch', () {
      expect(OfferVisibility.isShared({'title': 'Honda Activa'}), isTrue);
      expect(OfferVisibility.isShared({'branchId': ''}), isTrue);
      expect(OfferVisibility.isShared({'branchId': '  '}), isTrue);
    });

    test('never a record left with one branch (older app versions)', () {
      expect(OfferVisibility.isShared({'branchId': 'erode_main'}), isFalse);
      expect(OfferVisibility.isShared(null), isFalse);
    });
  });

  group('wired into the app', () {
    String read(String path) => File(path).readAsStringSync();

    test('member home and the admin list show the same shared offers', () {
      expect(
        read('lib/providers/home_provider.dart'),
        contains('OfferVisibility.isShared('),
      );
      final admin = read(
        'lib/presentation/widgets/admin/offers_management.dart',
      );
      expect(admin, contains('OfferVisibility.isShared('));
      expect(admin, isNot(contains('adminBranchId')));
    });

    test(
      'a new offer never gets a branch and only the super admin adds it',
      () {
        final source = read('lib/services/platform/offer_service.dart');
        expect(source, isNot(contains("'branchId'")));
        expect(source, contains('Offer not created: super admin only'));
      },
    );

    test('the new-offer push goes to members of every branch', () {
      final source = read(
        'lib/services/notifications/notification_service.dart',
      );
      final start = source.indexOf('sendBroadcastNewOfferNotification');
      final body = source.substring(start, start + 1500);
      expect(body, isNot(contains("where('branchId'")));
      expect(body, contains("role != 'super_admin'"));
    });

    test('only the super admin console can edit offers', () {
      expect(
        read('lib/presentation/screens/super_admin/super_admin_page.dart'),
        contains('OffersManagement(canEdit: true)'),
      );
      expect(
        read('lib/presentation/screens/admin/admin_home_page.dart'),
        contains('const OffersManagement()'),
      );
    });
  });
}
