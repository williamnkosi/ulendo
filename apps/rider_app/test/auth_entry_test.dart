import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/login_page.dart';
import 'package:rider_app/welcome_page.dart';
import 'package:ulendo_core/ulendo_core.dart';

class _AuthBloc extends Mock implements AuthBloc {}

void main() {
  late AuthBloc bloc;

  setUpAll(() {
    registerFallbackValue(const SignInRequested(email: '', password: ''));
  });

  setUp(() {
    bloc = _AuthBloc();
    when(() => bloc.state).thenReturn(const Unauthenticated());
    when(() => bloc.stream).thenAnswer((_) => const Stream<AuthState>.empty());
  });

  for (final signUp in [false, true]) {
    testWidgets('keyboard submits ${signUp ? 'registration' : 'sign-in'}', (
      tester,
    ) async {
      await tester.pumpWidget(
        BlocProvider<AuthBloc>.value(
          value: bloc,
          child: MaterialApp(home: RiderLoginPage(isSignUp: signUp)),
        ),
      );
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'rider@example.com');
      await tester.enterText(fields.at(1), 'password123');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      final event = verify(() => bloc.add(captureAny())).captured.single;
      if (signUp) {
        expect(event, isA<SignUpRequested>());
      } else {
        expect(event, isA<SignInRequested>());
      }
      expect(
        tester.widget<TextField>(find.byType(TextField).last).obscureText,
        isTrue,
      );
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField).last).obscureText,
        isFalse,
      );
    });
  }

  testWidgets('welcome offers separate sign-in and registration destinations', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/welcome',
      routes: [
        GoRoute(path: '/welcome', builder: (_, __) => const RiderWelcomePage()),
        GoRoute(
          path: '/sign-in',
          builder: (_, __) => const Text('Login destination'),
        ),
        GoRoute(
          path: '/sign-up',
          builder: (_, __) => const Text('Registration destination'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Login destination'), findsOneWidget);
    router.go('/welcome');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create rider account'));
    await tester.pumpAndSettle();
    expect(find.text('Registration destination'), findsOneWidget);
  });
}
