import 'package:flutter/material.dart';

import 'package:balaji_points/core/constants/app_constants.dart';
import 'package:balaji_points/core/design/app_radius.dart';

/// The leading picture of a notification card: the app logo, with the
/// notification's category icon in a small badge on its corner (the way a
/// phone shows a push).
class NotificationLogoBadge extends StatelessWidget {
  const NotificationLogoBadge({
    super.key,
    required this.icon,
    required this.soft,
    required this.ink,
  });

  /// The category's icon.
  final IconData icon;

  /// Badge background and icon colour.
  final Color soft;
  final Color ink;

  static const double size = 46;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size + 6,
      height: size + 6,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipRRect(
            borderRadius: AppRadius.md12,
            child: Image.asset(
              AppConstants.logoPath,
              key: const ValueKey('notification-app-logo'),
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                  .round(),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: soft,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.surface,
                  width: 2,
                ),
              ),
              child: Icon(icon, size: 12, color: ink),
            ),
          ),
        ],
      ),
    );
  }
}
