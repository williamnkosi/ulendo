import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/account/driver_registration_cubit.dart';
import 'package:driver_app/account/driver_registration_page.dart';
import 'package:driver_app/account/driver_registration_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/ulendo_core.dart';

class MockRegistration extends Mock implements DriverRegistrationRepository {}

class MockAuth extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

const fields = {
  'firstName': 'Jane',
  'lastName': 'Doe',
  'phoneNumber': '+265991234567',
  'vehicleMake': 'Toyota',
  'vehicleModel': 'Vitz',
  'vehicleYear': '2020',
  'vehicleColor': 'Blue',
  'plate': 'ABC123',
};

void main() {
  setUpAll(() => registerFallbackValue(<String, String>{}));
  late MockRegistration repository;
  late DriverRegistrationCubit cubit;
  setUp(() {
    repository = MockRegistration();
    when(() => repository.load()).thenAnswer(
      (_) async => const DriverRegistration(
        fields: {},
        step: 0,
        enrolled: false,
        hasActiveRide: false,
      ),
    );
    when(() => repository.saveDraft(any(), any())).thenAnswer((_) async {});
    cubit = DriverRegistrationCubit(repository);
  });
  tearDown(() => cubit.close());

  blocTest<DriverRegistrationCubit, DriverRegistrationState>(
    'restores unfinished setup on a new session',
    build: () {
      when(() => repository.load()).thenAnswer(
        (_) async => const DriverRegistration(
          fields: fields,
          step: 2,
          enrolled: false,
          hasActiveRide: false,
        ),
      );
      return DriverRegistrationCubit(repository);
    },
    act: (bloc) => bloc.load(),
    expect: () => [
      const RegistrationLoading(),
      const RegistrationEditing(fields, 2),
    ],
  );

  test('enrolled sessions and assigned trips open home; incomplete accounts cannot', () async {
    await cubit.load();
    expect(cubit.state, isA<RegistrationEditing>());
    for (final active in [false, true]) {
      when(() => repository.load()).thenAnswer(
        (_) async => DriverRegistration(
          fields: fields,
          step: 2,
          enrolled: !active,
          hasActiveRide: active,
        ),
      );
      await cubit.load();
      expect(cubit.state, isA<RegistrationReady>());
    }
  });

  test(
    'submission failure retains entries, does not sign out, and permits retry',
    () async {
      await cubit.load();
      cubit.change(fields, 2);
      when(() => repository.submit(any())).thenThrow(StateError('offline'));
      await cubit.submit();
      final state = cubit.state as RegistrationFailure;
      expect(state.fields, fields);
      expect(state.message, isNotEmpty);
      final result = Completer<void>();
      when(() => repository.submit(any())).thenAnswer((_) => result.future);
      when(() => repository.load()).thenAnswer(
        (_) async => const DriverRegistration(
          fields: fields,
          step: 2,
          enrolled: true,
          hasActiveRide: false,
        ),
      );
      final submission = cubit.submit();
      await cubit.submit();
      expect(cubit.state, isA<RegistrationSubmitting>());
      result.complete();
      await submission;
      expect(cubit.state, isA<RegistrationConfirmed>());
      cubit.continueToHome();
      expect(cubit.state, isA<RegistrationReady>());
      verify(() => repository.submit(any())).called(2);
    },
  );

  test('submit reply cannot open Home without authoritative enrollment confirmation', () async {
    await cubit.load();
    cubit.change(fields, 2);
    when(() => repository.submit(any())).thenAnswer((_) async {});
    // The endpoint replied, but the server readiness check is still incomplete.
    await cubit.submit();
    expect(cubit.state, isA<RegistrationFailure>());
    expect((cubit.state as RegistrationFailure).fields, fields);
    cubit.continueToHome();
    expect(cubit.state, isA<RegistrationFailure>());
  });

  test(
    'verification failure retains entries and cannot bypass confirmation',
    () async {
      await cubit.load();
      cubit.change(fields, 2);
      when(() => repository.submit(any())).thenAnswer((_) async {});
      when(() => repository.load()).thenThrow(StateError('connection lost'));
      await cubit.submit();
      expect(cubit.state, isA<RegistrationFailure>());
      expect((cubit.state as RegistrationFailure).fields, fields);
      cubit.continueToHome();
      expect(cubit.state, isA<RegistrationFailure>());
    },
  );

  test('waits for verification, ignores duplicate submit/load and requires explicit continue', () async {
    await cubit.load();
    cubit.change(fields, 2);
    when(() => repository.submit(any())).thenAnswer((_) async {});
    final verification = Completer<DriverRegistration>();
    when(() => repository.load()).thenAnswer((_) => verification.future);
    final submit = cubit.submit();
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state, isA<RegistrationSubmitting>());
    cubit.continueToHome();
    await cubit.submit();
    await cubit.load();
    expect(cubit.state, isA<RegistrationSubmitting>());
    verification.complete(
      const DriverRegistration(
        fields: fields,
        step: 2,
        enrolled: true,
        hasActiveRide: false,
      ),
    );
    await submit;
    expect(cubit.state, isA<RegistrationConfirmed>());
    await cubit.load();
    expect(cubit.state, isA<RegistrationConfirmed>());
    verify(() => repository.submit(any())).called(1);
    cubit.continueToHome();
    expect(cubit.state, isA<RegistrationReady>());
  });

  testWidgets(
    'failed enrollment shows all entries, Retry and Sign out; success shows confirmation',
    (tester) async {
      final auth = MockAuth();
      whenListen(
        auth,
        const Stream<AuthState>.empty(),
        initialState: const AuthInitial(),
      );
      await cubit.load();
      cubit.change(fields, 2);
      when(() => repository.submit(any())).thenThrow(StateError('offline'));
      await tester.pumpWidget(
        MaterialApp(
          home: MultiBlocProvider(
            providers: [
              BlocProvider<AuthBloc>.value(value: auth),
              BlocProvider<DriverRegistrationCubit>.value(value: cubit),
            ],
            child: const DriverRegistrationPage(),
          ),
        ),
      );
      final submit = find.text('Confirm and finish registration');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      final retry = find.text('Retry');
      await tester.ensureVisible(retry);
      expect(find.text('Registration not confirmed'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
      expect(find.text('Continue to Home'), findsNothing);
      expect((cubit.state as RegistrationFailure).fields, fields);
      when(() => repository.submit(any())).thenAnswer((_) async {});
      when(() => repository.load()).thenAnswer(
        (_) async => const DriverRegistration(
          fields: fields,
          step: 2,
          enrolled: true,
          hasActiveRide: false,
        ),
      );
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text('Registration complete'), findsOneWidget);
      expect(find.text('Continue to Home'), findsOneWidget);
      expect(find.text('Your driver account is ready.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('invalid year or phone does not reach enrollment', () async {
    await cubit.load();
    for (final invalid in [
      {...fields, 'vehicleYear': '1800'},
      {...fields, 'phoneNumber': 'bad'},
    ]) {
      cubit.change(invalid, 2);
      await cubit.submit();
      expect((cubit.state as RegistrationEditing).error, isNotNull);
    }
    verifyNever(() => repository.submit(any()));
  });

  test('closing an unfinished form saves fields and current step', () async {
    await cubit.load();
    cubit.change(fields, 1);
    await cubit.close();
    verify(() => repository.saveDraft(fields, 1)).called(1);
  });

  testWidgets(
    'personal and vehicle details reach review before any enrollment call',
    (tester) async {
      final auth = MockAuth();
      whenListen(
        auth,
        const Stream<AuthState>.empty(),
        initialState: const AuthInitial(),
      );
      await cubit.load();
      await tester.pumpWidget(
        MaterialApp(
          home: MultiBlocProvider(
            providers: [
              BlocProvider<AuthBloc>.value(value: auth),
              BlocProvider<DriverRegistrationCubit>.value(value: cubit),
            ],
            child: const DriverRegistrationPage(),
          ),
        ),
      );
      Future<void> fill(String key) async {
        final finder = find.byKey(ValueKey(key));
        await tester.ensureVisible(finder);
        await tester.enterText(finder, fields[key]!);
      }

      Future<void> next() async {
        final button = find.widgetWithText(ElevatedButton, 'Continue');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await next();
      expect(find.text('Required'), findsWidgets);
      for (final key in ['firstName', 'lastName', 'phoneNumber']) {
        await fill(key);
      }
      await next();
      for (final key in [
        'vehicleMake',
        'vehicleModel',
        'vehicleYear',
        'vehicleColor',
        'plate',
      ]) {
        await fill(key);
      }
      await next();
      expect(find.text('Review and submit'), findsOneWidget);
      verifyNever(() => repository.submit(any()));
      final edit = find.text('Edit personal details');
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(find.text('Jane'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
