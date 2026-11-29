import 'dart:async';

import 'package:driver_app/services/ride_management_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_models/models/ride_notification_message.dart';

class MockAuth extends Mock implements FirebaseAuth {}

class MockUser extends Mock implements User {}

class MockDatabase extends Mock implements FirebaseDatabase {}

class MockReference extends Mock implements DatabaseReference {}

class MockEvent extends Mock implements DatabaseEvent {}

class MockSnapshot extends Mock implements DataSnapshot {}

DatabaseEvent event(Object? value) {
  final snapshot = MockSnapshot();
  final result = MockEvent();
  when(() => snapshot.value).thenReturn(value);
  when(() => result.snapshot).thenReturn(snapshot);
  return result;
}

void main() {
  late RideManagementService service;
  late MockAuth auth;
  late MockReference pointerRef;
  late MockReference firstRef;
  late StreamController<DatabaseEvent> pointer;
  late StreamController<DatabaseEvent> firstRide;
  late StreamController<DatabaseEvent> secondRide;
  late List<RideNotificationMessage> offers;
  late List<Object> errors;
  late StreamSubscription<RideNotificationMessage> subscription;

  Map<String, Object?> record(
    String id, {
    String status = 'offered',
    String driver = 'driver-123',
  }) => {'rideId': id, 'driverId': driver, 'status': status};

  Future<void> flush() => Future<void>.delayed(Duration.zero);
  Future<void> assign(String? id) async {
    pointer.add(event(id));
    await flush();
  }

  setUp(() {
    final db = MockDatabase();
    auth = MockAuth();
    final user = MockUser();
    when(() => auth.currentUser).thenReturn(user);
    when(() => user.uid).thenReturn('driver-123');
    pointer = StreamController<DatabaseEvent>.broadcast();
    firstRide = StreamController<DatabaseEvent>.broadcast();
    secondRide = StreamController<DatabaseEvent>.broadcast();
    pointerRef = MockReference();
    firstRef = MockReference();
    final secondRef = MockReference();
    when(() => db.ref('drivers/driver-123/activeRideId'))
        .thenReturn(pointerRef);
    when(() => db.ref('active_rides/ride-1')).thenReturn(firstRef);
    when(() => db.ref('active_rides/ride-2')).thenReturn(secondRef);
    when(() => pointerRef.onValue).thenAnswer((_) => pointer.stream);
    when(() => firstRef.onValue).thenAnswer((_) => firstRide.stream);
    when(() => secondRef.onValue).thenAnswer((_) => secondRide.stream);
    service = RideManagementService(database: db, auth: auth);
    offers = [];
    errors = [];
    subscription = service.watchRideOffers().listen(
      offers.add,
      onError: (Object error) => errors.add(error),
    );
  });
  tearDown(() async {
    await subscription.cancel();
    await pointer.close();
    await firstRide.close();
    await secondRide.close();
  });

  test(
    'existing assignment produces an offer without any notification',
    () async {
      await assign('ride-1');
      firstRide.add(event(record('ride-1')));
      await flush();
      expect(offers.single.rideId, 'ride-1');
      expect(errors, isEmpty);
    },
  );

  test(
    'location updates and repeated pointer values do not repeat the offer',
    () async {
      await assign('ride-1');
      firstRide.add(event(record('ride-1')));
      firstRide.add(
        event({
          ...record('ride-1'),
          'driverLocation': {'latitude': 1},
        }),
      );
      await assign('ride-1');
      await flush();
      expect(offers, hasLength(1));
    },
  );

  test(
    'changing or clearing assignment cancels the previous ride listener',
    () async {
      await assign('ride-1');
      await assign('ride-2');
      expect(firstRide.hasListener, isFalse);
      firstRide.add(event(record('ride-1')));
      secondRide.add(event(record('ride-2')));
      await flush();
      expect(offers.single.rideId, 'ride-2');
      await assign(null);
      expect(secondRide.hasListener, isFalse);
    },
  );

  test(
    'accepted and completed rides are not displayed as new offers',
    () async {
      await assign('ride-1');
      firstRide.add(event(record('ride-1', status: 'accepted')));
      firstRide.add(event(record('ride-1', status: 'completed')));
      await flush();
      expect(offers, isEmpty);
    },
  );

  test('a ride assigned to another driver is rejected', () async {
    await assign('ride-1');
    firstRide.add(event(record('ride-1', driver: 'someone-else')));
    await flush();
    expect(offers, isEmpty);
    expect(errors.single, isA<RideManagementException>());
  });

  test('pointer errors propagate and cancelling releases listeners', () async {
    pointer.addError(StateError('Read denied'));
    await flush();
    expect(errors, hasLength(1));
    await assign('ride-1');
    await subscription.cancel();
    expect(pointer.hasListener, isFalse);
    expect(firstRide.hasListener, isFalse);
  });

  test('unsigned callers cannot start an assignment listener', () async {
    when(() => auth.currentUser).thenReturn(null);
    await expectLater(
      service.watchRideOffers().first,
      throwsA(isA<RideManagementException>()),
    );
  });

  test(
    'offer details are discarded if the pointer changed during loading',
    () async {
      final live = MockSnapshot();
      final currentPointer = MockSnapshot();
      when(() => live.exists).thenReturn(true);
      when(() => live.value).thenReturn(record('ride-1'));
      when(() => currentPointer.value).thenReturn('ride-1');
      when(() => firstRef.get()).thenAnswer((_) async => live);
      when(() => pointerRef.get()).thenAnswer((_) async => currentPointer);
      expect(await service.getRideDetails('ride-1'), isNotNull);
      when(() => currentPointer.value).thenReturn('ride-2');
      expect(await service.getRideDetails('ride-1'), isNull);
    },
  );
}
