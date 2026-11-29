import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:driver_app/services/driver_auth_repository.dart';
import 'package:driver_app/services/ride_management_service.dart';
import 'package:ulendo_core/messaging/fcm_service.dart';

class MockAuth extends Mock implements FirebaseAuth {}

class MockUser extends Mock implements User {}

class MockCommands extends Mock implements RideManagementService {}

class MockNotifications extends Mock implements FCMService {}

void main() {
  setUpAll(() => registerFallbackValue(() async {}));
  late MockAuth auth;
  late MockCommands commands;
  late MockNotifications notifications;
  late DriverAuthRepository repository;
  setUp(() {
    auth = MockAuth();
    commands = MockCommands();
    notifications = MockNotifications();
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
    );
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
