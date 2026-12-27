import 'package:flutter/material.dart';
import 'package:ulendo_ui/theme/tokens/app_radii.dart';
import 'package:ulendo_ui/theme/tokens/app_spacing.dart';

import 'rider_notification_cubit.dart';

/// Tappable foreground alert banner that routes the rider to the active trip.
class RiderNotificationBanner extends StatelessWidget {
  const RiderNotificationBanner({
    super.key,
    required this.alert,
    required this.onTap,
    required this.onDismiss,
  });

  final RiderRideAlert alert;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<AppSpacing>() ?? defaultAppSpacing;
    final radii = theme.extension<AppRadii>() ?? defaultAppRadii;

    return Semantics(
      liveRegion: true,
      button: true,
      label: '${alert.title}. ${alert.body}. Tap to view your ride.',
      child: Material(
        key: const Key('rider_notification_banner'),
        color: theme.colorScheme.primary,
        elevation: 6,
        borderRadius: BorderRadius.circular(radii.m),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: spacing.m,
              vertical: spacing.s + 4,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.notifications_active_outlined,
                  color: theme.colorScheme.onPrimary,
                ),
                SizedBox(width: spacing.s + 4),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        alert.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: theme.colorScheme.onPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        alert.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Dismiss notification',
                  onPressed: onDismiss,
                  icon: Icon(Icons.close, color: theme.colorScheme.onPrimary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
