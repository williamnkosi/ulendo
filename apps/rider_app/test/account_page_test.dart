import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/account/account_page.dart';
import 'package:rider_app/account/edit_profile_page.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_models/ulendo_models.dart';
import 'package:ulendo_ui/ulendo_ui.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockUserDataRepository extends Mock implements UserDataRepository {}

void main() {
  const initialProfile = UserModel(
    uid: 'rider-1',
    email: 'jane@example.test',
    firstName: 'Jane',
    lastName: 'Banda',
    phoneNumber: '+265991234567',
  );

  const updatedProfile = UserModel(
    uid: 'rider-1',
    email: 'jane@example.test',
    firstName: 'Chisomo',
    lastName: 'Phiri',
    phoneNumber: '+265888111222',
  );

  late _MockAuthRepository authRepository;
  late _MockUserDataRepository userDataRepository;
  late StreamController<UserModel?> profileStream;
  late UserDataBloc userDataBloc;

  Future<void> pumpAccountPage(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    authRepository = _MockAuthRepository();
    userDataRepository = _MockUserDataRepository();
    profileStream = StreamController<UserModel?>.broadcast();
    when(() => userDataRepository.watchUser('rider-1'))
        .thenAnswer((_) => profileStream.stream);

    userDataBloc = UserDataBloc(userDataRepository: userDataRepository)
      ..add(const UserDataLoaded('rider-1'));

    addTearDown(() async {
      await userDataBloc.close();
      await profileStream.close();
    });

    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<AuthRepository>.value(value: authRepository),
          RepositoryProvider<UserDataRepository>.value(
            value: userDataRepository,
          ),
        ],
        child: BlocProvider<UserDataBloc>.value(
          value: userDataBloc,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const AccountPage(fallbackEmail: 'fallback@example.test'),
          ),
        ),
      ),
    );

    profileStream.add(initialProfile);
    await tester.pumpAndSettle();
  }

  testWidgets('renders live rider profile without demo view or sample copy', (
    tester,
  ) async {
    await pumpAccountPage(tester);

    expect(find.byType(AccountDemoView), findsNothing);
    expect(find.text('Sample rider'), findsNothing);
    expect(find.text('Unavailable in demo'), findsNothing);
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('JB'), findsOneWidget);
    expect(find.text('Jane Banda'), findsOneWidget);
    expect(find.text('+265991234567'), findsOneWidget);
    expect(find.text('jane@example.test'), findsOneWidget);
    expect(find.text('Personal details'), findsOneWidget);
    expect(find.text('About Ulendo'), findsOneWidget);
    expect(find.text('Version 0.1.0'), findsOneWidget);
  });

  testWidgets('editing personal details validates input and updates profile', (
    tester,
  ) async {
    await pumpAccountPage(tester);

    when(
      () => userDataRepository.updateUser(
        uid: 'rider-1',
        firstName: 'Chisomo',
        lastName: 'Phiri',
        phoneNumber: '+265888111222',
        profileImageUrl: '',
      ),
    ).thenAnswer((_) async {});
    when(() => userDataRepository.getUser('rider-1'))
        .thenAnswer((_) async => updatedProfile);

    await tester.tap(find.text('Personal details'));
    await tester.pumpAndSettle();

    expect(find.byType(EditProfilePage), findsOneWidget);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), '123');
    await tester.enterText(fields.at(2), '   ');
    await tester.enterText(fields.at(3), 'abc');
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.text('Enter a valid name'), findsOneWidget);
    expect(find.text('Name is required'), findsOneWidget);
    expect(find.text('Enter a phone number with 7–15 digits'), findsOneWidget);
    verifyNever(
      () => userDataRepository.updateUser(
        uid: any(named: 'uid'),
        firstName: any(named: 'firstName'),
        lastName: any(named: 'lastName'),
        phoneNumber: any(named: 'phoneNumber'),
        profileImageUrl: any(named: 'profileImageUrl'),
      ),
    );

    await tester.enterText(fields.at(1), 'Chisomo');
    await tester.enterText(fields.at(2), 'Phiri');
    await tester.enterText(fields.at(3), '+265888111222');
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.byType(EditProfilePage), findsNothing);
    expect(find.text('Profile updated'), findsOneWidget);
    expect(find.text('CP'), findsOneWidget);
    expect(find.text('Chisomo Phiri'), findsOneWidget);
    expect(find.text('+265888111222'), findsOneWidget);
  });

  testWidgets('profile save failure retains entered values and allows retry', (
    tester,
  ) async {
    await pumpAccountPage(tester);

    when(
      () => userDataRepository.updateUser(
        uid: 'rider-1',
        firstName: 'Chisomo',
        lastName: 'Phiri',
        phoneNumber: '+265888111222',
        profileImageUrl: '',
      ),
    ).thenThrow(StateError('Offline'));

    await tester.tap(find.text('Personal details'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), 'Chisomo');
    await tester.enterText(fields.at(2), 'Phiri');
    await tester.enterText(fields.at(3), '+265888111222');
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.byType(EditProfilePage), findsOneWidget);
    expect(
      find.text('Unable to save your profile. Please try again.'),
      findsOneWidget,
    );
    expect(
      tester.widget<TextFormField>(fields.at(1)).controller!.text,
      'Chisomo',
    );
    expect(
      tester.widget<TextFormField>(fields.at(2)).controller!.text,
      'Phiri',
    );
    expect(
      tester.widget<TextFormField>(fields.at(3)).controller!.text,
      '+265888111222',
    );

    when(
      () => userDataRepository.updateUser(
        uid: 'rider-1',
        firstName: 'Chisomo',
        lastName: 'Phiri',
        phoneNumber: '+265888111222',
        profileImageUrl: '',
      ),
    ).thenAnswer((_) async {});
    when(() => userDataRepository.getUser('rider-1'))
        .thenAnswer((_) async => updatedProfile);

    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.byType(EditProfilePage), findsNothing);
    expect(find.text('Profile updated'), findsOneWidget);
    expect(find.text('Chisomo Phiri'), findsOneWidget);
  });

  testWidgets(
    'sign out requires confirmation, shows progress, and recovers on error',
    (tester) async {
      await pumpAccountPage(tester);

      // Cancel does not call signOut.
      await tester.ensureVisible(find.text('Sign out'));
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();

      expect(find.text('Sign out?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      verifyNever(() => authRepository.signOut());

      // Confirm shows progress and recovers on error.
      final failingSignOut = Completer<void>();
      when(() => authRepository.signOut())
          .thenAnswer((_) => failingSignOut.future);

      await tester.ensureVisible(find.text('Sign out'));
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
      await tester.pump();

      expect(find.text('Signing out...'), findsOneWidget);
      failingSignOut.completeError(StateError('Offline'));
      await tester.pumpAndSettle();

      expect(
        find.text('Unable to sign out. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Sign out'), findsOneWidget);

      // Retry succeeds.
      when(() => authRepository.signOut()).thenAnswer((_) async {});
      await tester.ensureVisible(find.text('Sign out'));
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
      await tester.pumpAndSettle();

      verify(() => authRepository.signOut()).called(2);
    },
  );
}
