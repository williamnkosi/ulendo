import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/app_router.dart';
import 'package:ulendo_core/ulendo_core.dart';

class _Auth extends Mock implements FirebaseAuth {}

class _User extends Mock implements User {}

class _AuthBloc extends Mock implements AuthBloc {}

class _AccountScreen extends StatefulWidget {
  const _AccountScreen(this.uid, this.onDispose);
  final String uid;
  final void Function(String) onDispose;

  @override
  State<_AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<_AccountScreen> {
  int count = 0;

  @override
  void dispose() {
    widget.onDispose(widget.uid);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        Text('${widget.uid}: $count'),
        TextButton(
          onPressed: () => setState(() => count++),
          child: const Text('Edit draft'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Private ride draft')),
            ),
          ),
          child: const Text('Open ride'),
        ),
      ],
    ),
  );
}

void main() {
  late FirebaseAuth auth;
  late StreamController<User?> sessions;
  late RiderAppRouter app;
  late List<String> disposed;

  User user(String uid) {
    final value = _User();
    when(() => value.uid).thenReturn(uid);
    when(() => value.email).thenReturn('$uid@example.test');
    return value;
  }

  Future<void> mount(WidgetTester tester, {User? initial}) async {
    auth = _Auth();
    sessions = StreamController<User?>.broadcast(sync: true);
    disposed = [];
    when(() => auth.currentUser).thenReturn(initial);
    when(() => auth.authStateChanges()).thenAnswer((_) => sessions.stream);
    app = RiderAppRouter(
      auth: auth,
      homeBuilder: (_, account) => _AccountScreen(account.uid, disposed.add),
    );
    final bloc = _AuthBloc();
    when(() => bloc.state).thenReturn(const Unauthenticated());
    when(() => bloc.stream).thenAnswer((_) => const Stream<AuthState>.empty());
    await tester.pumpWidget(
      BlocProvider<AuthBloc>.value(
        value: bloc,
        child: MaterialApp.router(routerConfig: app.router),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      app.dispose();
      expect(sessions.hasListener, isFalse);
      await sessions.close();
    });
  }

  testWidgets('signed-out protected navigation lands on Welcome', (
    tester,
  ) async {
    await mount(tester);
    expect(find.text('Welcome to Ulendo'), findsOneWidget);
    app.router.go('/home');
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Ulendo'), findsOneWidget);
    for (final path in ['/sign-in', '/sign-up']) {
      app.router.go(path);
      await tester.pumpAndSettle();
      expect(app.router.routeInformationProvider.value.uri.path, path);
    }
  });

  testWidgets('restored and newly signed-in accounts resume home', (
    tester,
  ) async {
    await mount(tester, initial: user('a'));
    expect(find.text('a: 0'), findsOneWidget);
    for (final path in ['/welcome', '/sign-in', '/sign-up']) {
      app.router.go(path);
      await tester.pumpAndSettle();
      expect(app.router.routeInformationProvider.value.uri.path, '/home');
    }
    sessions.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Ulendo'), findsOneWidget);
    sessions.add(user('b'));
    await tester.pumpAndSettle();
    expect(find.text('b: 0'), findsOneWidget);
    expect(disposed, contains('a'));
  });

  testWidgets(
    'sign-out removes pushed drafts and same-account login starts fresh',
    (tester) async {
      await mount(tester, initial: user('a'));
      await tester.tap(find.text('Edit draft'));
      await tester.pump();
      await tester.tap(find.text('Open ride'));
      await tester.pumpAndSettle();
      expect(find.text('Private ride draft'), findsOneWidget);
      sessions.add(null);
      await tester.pumpAndSettle();
      expect(find.text('Private ride draft'), findsNothing);
      expect(find.text('Welcome to Ulendo'), findsOneWidget);
      expect(disposed, contains('a'));
      sessions.add(user('a'));
      await tester.pumpAndSettle();
      expect(find.text('a: 0'), findsOneWidget);
    },
  );

  testWidgets(
    'direct account switch removes prior account state and pushed routes',
    (tester) async {
      await mount(tester, initial: user('a'));
      await tester.tap(find.text('Open ride'));
      await tester.pumpAndSettle();
      sessions.add(user('b'));
      await tester.pumpAndSettle();
      expect(find.text('Private ride draft'), findsNothing);
      expect(find.text('b: 0'), findsOneWidget);
      expect(disposed, contains('a'));
    },
  );

  testWidgets('same-account refresh preserves drafts', (tester) async {
    await mount(tester, initial: user('a'));
    await tester.tap(find.text('Edit draft'));
    await tester.pump();
    sessions.add(user('a'));
    await tester.pumpAndSettle();
    expect(find.text('a: 1'), findsOneWidget);
    expect(disposed, isEmpty);
  });
}
