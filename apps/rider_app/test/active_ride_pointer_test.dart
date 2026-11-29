import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';

class MockFunctions extends Mock implements FirebaseFunctions {}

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
  late MockAuth auth;
  late MockDatabase database;
  late MockReference pointer;
  late TripManagementRepositoryImpl repository;

  setUp(() {
    auth = MockAuth();
    database = MockDatabase();
    pointer = MockReference();
    final user = MockUser();
    when(() => auth.currentUser).thenReturn(user);
    when(() => user.uid).thenReturn('rider-123');
    when(() => database.ref('riderState/rider-123/activeRideId'))
        .thenReturn(pointer);
    repository = TripManagementRepositoryImpl(
      functions: MockFunctions(),
      auth: auth,
      database: database,
    );
  });

  test(
    'delivers the existing pointer from the initial database snapshot',
    () async {
      when(() => pointer.onValue)
          .thenAnswer((_) => Stream.value(event('ride-existing')));
      expect(await repository.watchActiveRideId().first, 'ride-existing');
      verify(() => database.ref('riderState/rider-123/activeRideId')).called(1);
    },
  );

  test('delivers null for a rider with no active trip', () async {
    when(() => pointer.onValue).thenAnswer((_) => Stream.value(event(null)));
    expect(await repository.watchActiveRideId().first, isNull);
  });

  test(
    'follows pointer replacement and removal without duplicate values',
    () async {
      when(() => pointer.onValue).thenAnswer(
        (_) => Stream.fromIterable([
          event(null),
          event('ride-1'),
          event('ride-1'),
          event('ride-2'),
          event(null),
        ]),
      );
      expect(await repository.watchActiveRideId().toList(), [
        null,
        'ride-1',
        'ride-2',
        null,
      ]);
    },
  );

  for (final value in ['', 123, '../invalid']) {
    test('malformed pointer $value is reported as an error', () async {
      when(() => pointer.onValue).thenAnswer((_) => Stream.value(event(value)));
      await expectLater(
        repository.watchActiveRideId().first,
        throwsFormatException,
      );
    });
  }

  test('permission errors propagate to the caller', () async {
    when(() => pointer.onValue)
        .thenAnswer((_) => Stream.error(StateError('Permission denied')));
    await expectLater(
      repository.watchActiveRideId().first,
      throwsA(isA<StateError>()),
    );
  });

  test('unsigned users cannot subscribe to another account', () async {
    when(() => auth.currentUser).thenReturn(null);
    await expectLater(
      repository.watchActiveRideId().first,
      throwsA(isA<StateError>()),
    );
    verifyNever(() => database.ref(any()));
  });

  test('cancelling the consumer cancels the database subscription', () async {
    final events = StreamController<DatabaseEvent>();
    final started = Completer<void>();
    events.onListen = started.complete;
    when(() => pointer.onValue).thenAnswer((_) => events.stream);
    final subscription = repository.watchActiveRideId().listen((_) {});
    await started.future;
    await subscription.cancel();
    expect(events.hasListener, isFalse);
    await events.close();
  });
}
