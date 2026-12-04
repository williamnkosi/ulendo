import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rider_app/account/account_page.dart';
import 'package:ulendo_ui/ulendo_ui.dart';

void main() {
  testWidgets('account demo renders and sign out is inert without providers', (
    tester,
  ) async {
    final observer = _RouteObserver();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        navigatorObservers: [observer],
        home: const AccountPage(),
      ),
    );
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Sample rider'), findsOneWidget);
    expect(find.text('+265 000 000 000 (sample)'), findsOneWidget);
    expect(find.text('Options are unavailable in this demo'), findsOneWidget);
    expect(observer.changes, 1);
    final route = ModalRoute.of(tester.element(find.byType(AccountPage)));
    final targets = [
      find.byType(CircleAvatar),
      find.text('Personal details'),
      find.text('Help & support'),
      find.text('About Ulendo'),
      for (var i = 0; i < 3; i++) find.byIcon(Icons.chevron_right).at(i),
      find.textContaining('Privacy policy'),
    ];
    for (final target in targets) {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(observer.changes, 1);
      expect(route!.isCurrent, isTrue);
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(Dialog), findsNothing);
    }
    // Privacy and Terms share one wrapped Text; hit the final line explicitly.
    final legal = tester.getRect(find.textContaining('Terms'));
    await tester.tapAt(Offset(legal.center.dx, legal.bottom - 2));
    await tester.ensureVisible(find.text('Sign out'));
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AccountPage), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    expect(observer.changes, 1);
    expect(route!.isCurrent, isTrue);
  });
}

class _RouteObserver extends NavigatorObserver {
  int changes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      changes++;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => changes++;

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      changes++;

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      changes++;
}
