import 'package:flutter/material.dart';

import '../theme/tokens/app_radii.dart';
import '../theme/tokens/app_spacing.dart';

/// A presentation-only preview with intentionally unavailable options.
class AccountDemoView extends StatelessWidget {
  const AccountDemoView({
    super.key,
    required this.sampleName,
    required this.samplePhone,
    required this.versionLabel,
  });

  final String sampleName;
  final String samplePhone;
  final String versionLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<AppSpacing>() ?? defaultAppSpacing;
    final radii = theme.extension<AppRadii>() ?? defaultAppRadii;
    Widget group(List<Widget> children) => DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(radii.m),
      ),
      child: Column(children: children),
    );
    Widget heading(String text) => Padding(
      padding: EdgeInsets.only(top: spacing.l, bottom: spacing.s),
      child: Text(text, style: theme.textTheme.titleMedium),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(spacing.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: CircleAvatar(
                radius: 44,
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(
                  Icons.person_outline,
                  size: 44,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            SizedBox(height: spacing.m),
            Text(
              sampleName,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            SizedBox(height: spacing.xs),
            Text(
              samplePhone,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            SizedBox(height: spacing.m),
            Text(
              'Demo profile · Sample details',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall,
            ),
            SizedBox(height: spacing.xs),
            const Text(
              'Options are unavailable in this demo',
              textAlign: TextAlign.center,
            ),
            heading('Your account'),
            group(const [
              _UnavailableRow(
                title: 'Personal details',
                icon: Icons.person_outline,
              ),
            ]),
            heading('Support & about'),
            group([
              const _UnavailableRow(
                title: 'Help & support',
                icon: Icons.help_outline,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              _UnavailableRow(
                title: 'About Ulendo',
                icon: Icons.info_outline,
                detail:
                    '$versionLabel\nPrivacy policy · Unavailable in demo\nTerms · Unavailable in demo',
              ),
            ]),
            SizedBox(height: spacing.l),
            const _UnavailableRow(
              title: 'Sign out',
              icon: Icons.logout,
              chevron: false,
            ),
          ],
        ),
      ),
    );
  }
}

class _UnavailableRow extends StatelessWidget {
  const _UnavailableRow({
    required this.title,
    required this.icon,
    this.detail,
    this.chevron = true,
  });
  final String title;
  final IconData icon;
  final String? detail;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      button: true,
      enabled: false,
      excludeSemantics: true,
      label: '$title. ${detail == null ? '' : '$detail. '}Unavailable in demo',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleMedium),
                  if (detail != null) ...[
                    const SizedBox(height: 8),
                    Text(detail!, style: theme.textTheme.bodyMedium),
                  ],
                  const SizedBox(height: 4),
                  Text('Unavailable in demo', style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            if (chevron) const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}
