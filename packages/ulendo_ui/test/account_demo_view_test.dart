import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ulendo_ui/ulendo_ui.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('wraps long identity and reaches options at scale $scale', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const Scaffold(
              body: AccountDemoView(
                sampleName: 'Sample rider with a very long display name',
                samplePhone: '+265 000 000 000 (sample phone number)',
                versionLabel: 'Version 0.1.0 (demo)',
              ),
            ),
          ),
        ),
      );
      expect(find.byType(CircleAvatar), findsOneWidget);
      expect(find.text('Demo profile · Sample details'), findsOneWidget);
      expect(find.text('Your account'), findsOneWidget);
      expect(find.text('Support & about'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsNWidgets(3));
      for (final title in [
        'Personal details',
        'Help & support',
        'About Ulendo',
        'Sign out',
      ]) {
        await tester.ensureVisible(find.text(title));
        await tester.pumpAndSettle();
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(find.textContaining('Privacy policy'), findsOneWidget);
      expect(find.textContaining('Terms'), findsOneWidget);
      expect(find.text('Unavailable in demo'), findsNWidgets(4));
      final disabled = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .where(
            (widget) =>
                widget.properties.enabled == false &&
                (widget.properties.label?.contains('Unavailable in demo') ??
                    false),
          )
          .toList();
      expect(disabled, hasLength(4));
      final signOut = tester.widget<OutlinedButton>(
        find.byType(OutlinedButton),
      );
      expect(signOut.onPressed, isNull);
      expect(signOut.onLongPress, isNull);
      for (final widget in disabled) {
        expect(widget.properties.onTap, isNull);
        expect(widget.properties.button, isTrue);
        expect(widget.properties.label, contains('Unavailable in demo'));
      }
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(AccountDemoView), findsOneWidget);
    });
  }
}
