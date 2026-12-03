import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:driver_app/services/driver_auth_repository.dart';
import 'package:driver_app/services/ride_management_service.dart';
import 'package:ulendo_core/messaging/messaging.dart';

class MockAuth extends Mock implements FirebaseAuth {}

class MockFunctions extends Mock implements FirebaseFunctions {}

class MockCallable extends Mock implements HttpsCallable {}

class MockResult extends Mock implements HttpsCallableResult<dynamic> {}

class MockCredential extends Mock implements UserCredential {}

class MockUser extends Mock implements User {}

class MockCommands extends Mock implements RideManagementService {}

class MockNotifications extends Mock implements DeviceRegistration {}

void main() {
  setUpAll(() => registerFallbackValue(() async {}));
  late MockAuth auth;
  late MockFunctions functions;
  late MockCommands commands;
  late MockNotifications notifications;
  late MockResult result;
  late DriverAuthRepository repository;
  setUp(() {
    auth = MockAuth();
    functions = MockFunctions();
    commands = MockCommands();
    notifications = MockNotifications();
    result = MockResult();
    final callable = MockCallable();
    when(() => functions.httpsCallable('getDriverEnrollmentFunction'))
        .thenReturn(callable);
    when(() => callable.call<dynamic>(any())).thenAnswer((_) async => result);
    when(() => result.data)
        .thenReturn({'needsOffline': false, 'hasActiveRide': false});
    final user = MockUser();
    when(() => auth.currentUser).thenReturn(user);
    when(() => user.uid).thenReturn('driver');
    when(() => auth.signOut()).thenAnswer((_) async {});
    when(
      () => auth.createUserWithEmailAndPassword(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => MockCredential());
    when(
      () => auth.signInWithEmailAndPassword(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => MockCredential());
    when(() => notifications.status)
        .thenReturn(DeviceRegistrationStatus.registered);
    when(() => notifications.prepareForSignOut('driver'))
        .thenAnswer((_) async {});

    when(() => commands.signOutSafely(any())).thenAnswer(
      (call) => (call.positionalArguments.single as Future<void> Function())(),
    );
    repository = DriverAuthRepository(
      commands: commands,
      registration: notifications,
      firebaseAuth: auth,
      functions: functions,
    );
  });
  test(
    'signup and sign-in authenticate without enrolling or signing out',
    () async {
      await repository.signUpWithEmailAndPassword(
        email: 'driver@test.dev',
        password: 'password',
      );
      await repository.signInWithEmailAndPassword(
        email: 'driver@test.dev',
        password: 'password',
      );
      verifyNever(() => functions.httpsCallable(any()));
      verifyNever(() => auth.signOut());
    },
  );
  test('duplicate signout shares cleanup and auth operation', () async {
    final pending = Completer<void>();
    when(() => notifications.prepareForSignOut('driver'))
        .thenAnswer((_) => pending.future);
    final first = repository.signOut();
    final second = repository.signOut();
    expect(identical(first, second), isTrue);
    pending.complete();
    await Future.wait([first, second]);
    verify(() => notifications.prepareForSignOut('driver')).called(1);
    verify(() => auth.signOut()).called(1);
  });
  test('SDK signout failure retries current-account registration', () async {
    when(() => auth.signOut()).thenThrow(StateError('SDK unavailable'));
    await expectLater(repository.signOut(), throwsStateError);
    verify(() => notifications.prepareForSignOut('driver')).called(1);
    verify(() => notifications.retry()).called(1);
  });
  test('unfinished setup can sign out without driver commands or notification setup', () async {
    await repository.signOut();
    verify(() => auth.signOut()).called(1);
    verifyNever(() => commands.signOutSafely(any()));
    verify(() => notifications.prepareForSignOut('driver')).called(1);
  });
  test('enrolled and legacy drivers confirm offline and clean notifications before signout', () async {
    when(() => result.data)
        .thenReturn({'needsOffline': true, 'hasActiveRide': false});
    await repository.signOut();
    verifyInOrder([
      () => commands.signOutSafely(any()),
      () => notifications.prepareForSignOut('driver'),
      () => auth.signOut(),
    ]);
  });
  test('offline rejection preserves authentication', () async {
    when(() => result.data).thenReturn({'needsOffline': true});
    when(() => commands.signOutSafely(any()))
        .thenThrow(StateError('Assigned ride'));
    await expectLater(repository.signOut(), throwsStateError);
    verifyNever(() => auth.signOut());
  });
  test('notification cleanup failure preserves authentication', () async {
    when(() => result.data).thenReturn({'needsOffline': true});
    when(() => notifications.prepareForSignOut('driver'))
        .thenThrow(StateError('offline'));
    await expectLater(repository.signOut(), throwsStateError);
    verifyNever(() => auth.signOut());
    verify(() => notifications.retry()).called(1);
  });
}
