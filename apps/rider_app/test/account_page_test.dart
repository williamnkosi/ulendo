import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rider_app/account/account_page.dart';
import 'package:ulendo_ui/ulendo_ui.dart';

void main() {
  testWidgets('account demo renders and sign out is inert without providers', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const AccountPage()),
    );
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Sample rider'), findsOneWidget);
    expect(find.text('+265 000 000 000 (sample)'), findsOneWidget);
    expect(find.text('Options are unavailable in this demo'), findsOneWidget);
    await tester.ensureVisible(find.text('Sign out'));
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AccountPage), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(Dialog), findsNothing);
  });
}
