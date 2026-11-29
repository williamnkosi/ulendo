import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:driver_app/services/driver_auth_repository.dart';
import 'package:driver_app/services/ride_management_service.dart';
import 'package:ulendo_core/messaging/fcm_service.dart';

class MockAuth extends Mock implements FirebaseAuth {}

class MockFunctions extends Mock implements FirebaseFunctions {}

class MockCallable extends Mock implements HttpsCallable {}

class MockResult extends Mock implements HttpsCallableResult<void> {}

class MockCredential extends Mock implements UserCredential {}

class MockUser extends Mock implements User {}

class MockCommands extends Mock implements RideManagementService {}

class MockNotifications extends Mock implements FCMService {}

void main() {
  setUpAll(() => registerFallbackValue(() async {}));
  late MockAuth auth;
  late MockCommands commands;
  late MockNotifications notifications;
  late DriverAuthRepository repository;
  late MockFunctions functions;
  late MockCallable enrollment;
  setUp(() {
    auth = MockAuth();
    commands = MockCommands();
    notifications = MockNotifications();
    functions = MockFunctions();
    enrollment = MockCallable();
    when(() => functions.httpsCallable('registerDriverFunction'))
        .thenReturn(enrollment);
    when(() => enrollment.call<void>()).thenAnswer((_) async => MockResult());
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
    final user = MockUser();
    when(() => auth.currentUser).thenReturn(user);
    when(() => user.uid).thenReturn('driver');
    when(() => auth.signOut()).thenAnswer((_) async {});
    when(() => commands.signOutSafely(any())).thenAnswer(
      (call) => (call.positionalArguments.single as Future<void> Function())(),
    );
    when(() => notifications.deleteFCMToken(driverId: 'driver'))
        .thenAnswer((_) async {});
    when(() => notifications.initialize('driver')).thenAnswer((_) async {});
    repository = DriverAuthRepository(
      commands: commands,
      notifications: notifications,
      firebaseAuth: auth,
      functions: functions,
    );
  });

  test(
    'signup waits for backend approval before exposing the authenticated user',
    () async {
      final events = StreamController<User?>();
      final approval = Completer<HttpsCallableResult<void>>();
      when(() => auth.authStateChanges()).thenAnswer((_) => events.stream);
      when(() => enrollment.call<void>()).thenAnswer((_) => approval.future);
      final seen = <User?>[];
      final subscription = repository.authStateChanges.listen(seen.add);
      final signup = repository.signUpWithEmailAndPassword(
        email: 'driver@example.test',
        password: 'password',
      );
      events.add(auth.currentUser);
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
      approval.complete(MockResult());
      await signup;
      await Future<void>.delayed(Duration.zero);
      expect(seen, [auth.currentUser]);
      verify(() => enrollment.call<void>()).called(1);
      await subscription.cancel();
      await events.close();
    },
  );

  test('sign-in resumes an interrupted enrollment', () async {
    await repository.signInWithEmailAndPassword(
      email: 'driver@example.test',
      password: 'password',
    );
    verify(() => enrollment.call<void>()).called(1);
  });

  test('failed enrollment signs out and reports the failure', () async {
    when(() => enrollment.call<void>())
        .thenThrow(StateError('Enrollment failed'));
    await expectLater(
      repository.signUpWithEmailAndPassword(
        email: 'driver@example.test',
        password: 'password',
      ),
      throwsStateError,
    );
    verify(() => auth.signOut()).called(1);
  });

  test('notification cleanup runs before authentication ends', () async {
    await repository.signOut();
    verifyInOrder([
      () => notifications.deleteFCMToken(driverId: 'driver'),
      () => auth.signOut(),
    ]);
  });

  test(
    'cleanup failure retains authentication and restores registration',
    () async {
      when(() => notifications.deleteFCMToken(driverId: 'driver'))
          .thenThrow(StateError('Cleanup failed'));
      await expectLater(repository.signOut(), throwsStateError);
      verifyNever(() => auth.signOut());
      verify(() => notifications.initialize('driver')).called(1);
    },
  );

  test(
    'offline rejection prevents authentication and notification cleanup',
    () async {
      when(() => commands.signOutSafely(any())).thenAnswer((_) async {
        throw RideManagementException('Finish the assigned ride');
      });
      await expectLater(
        repository.signOut(),
        throwsA(isA<RideManagementException>()),
      );
      verifyNever(() => auth.signOut());
      verifyNever(
        () => notifications.deleteFCMToken(driverId: any(named: 'driverId')),
      );
    },
  );
}
