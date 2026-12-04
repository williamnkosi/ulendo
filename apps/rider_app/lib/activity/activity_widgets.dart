import 'package:flutter/material.dart';
import 'package:ulendo_ui/theme/tokens/app_spacing.dart';
import 'package:ulendo_ui/theme/tokens/app_radii.dart';

class ActivityBody extends StatelessWidget {
  const ActivityBody({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.all(
        (Theme.of(context).extension<AppSpacing>() ?? defaultAppSpacing).l,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

class SampleNotice extends StatelessWidget {
  const SampleNotice({
    super.key,
    this.message = 'These rides are examples for preview only.',
  });
  final String message;
  @override
  Widget build(BuildContext context) => ActivityCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sample activity', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(message),
      ],
    ),
  );
}

class ActivityHeading extends StatelessWidget {
  const ActivityHeading(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 12),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}

class ActivityCard extends StatelessWidget {
  const ActivityCard({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
  });
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radii = theme.extension<AppRadii>() ?? defaultAppRadii;
    final content = Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(radii.m),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    );
    if (onTap == null) return content;
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: content,
    );
  }
}

class RideRoute extends StatelessWidget {
  const RideRoute({super.key, required this.pickup, required this.destination});
  final String pickup, destination;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      RideField(label: 'Pickup', value: pickup),
      const SizedBox(height: 16),
      RideField(label: 'Destination', value: destination),
    ],
  );
}

class RideField extends StatelessWidget {
  const RideField({super.key, required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 4),
      Text(value, style: Theme.of(context).textTheme.bodyLarge),
    ],
  );
}
