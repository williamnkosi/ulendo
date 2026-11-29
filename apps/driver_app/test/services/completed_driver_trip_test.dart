// Test-only doubles for Firebase's platform-facing SDK classes.
// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:driver_app/services/ride_management_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_models/models/ride_status.dart';

class MockAuth extends Mock implements FirebaseAuth {}

class MockUser extends Mock implements User {}

class MockFirestore extends Mock implements FirebaseFirestore {}

class MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class MockDocument extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class MockSnapshot extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

void main() {
  late RideManagementService service;
  late MockSnapshot snapshot;
  late MockDocument document;
  late Map<String, dynamic> data;

  setUp(() {
    final auth = MockAuth();
    final user = MockUser();
    final firestore = MockFirestore();
    final collection = MockCollection();
    document = MockDocument();
    snapshot = MockSnapshot();
    when(() => auth.currentUser).thenReturn(user);
    when(() => user.uid).thenReturn('driver');
    when(() => firestore.collection('rides')).thenReturn(collection);
    when(() => collection.doc('ride-123')).thenReturn(document);
    when(() => document.get(const GetOptions(source: Source.server)))
        .thenAnswer((_) async => snapshot);
    when(() => snapshot.exists).thenReturn(true);
    data = {
      'rideId': 'ride-123',
      'riderId': 'rider',
      'driverId': 'driver',
      'status': 'completed',
      'pickup': {'latitude': 1, 'longitude': 2, 'address': 'Pickup'},
      'dropoff': {'latitude': 3, 'longitude': 4, 'address': 'Dropoff'},
    };
    when(() => snapshot.data()).thenAnswer((_) => data);
    service = RideManagementService(auth: auth, firestore: firestore);
  });

  test('requires server history owned by this driver', () async {
    expect(
      (await service.getCompletedTrip('ride-123'))?.status,
      RideStatus.completed,
    );
    verify(() => document.get(const GetOptions(source: Source.server)))
        .called(1);
  });

  test('missing history does not prove completion', () async {
    when(() => snapshot.exists).thenReturn(false);
    expect(await service.getCompletedTrip('ride-123'), isNull);
  });

  for (final mismatch in [
    {'rideId': 'other'},
    {'driverId': 'other'},
    {'status': 'accepted'},
  ]) {
    test('rejects mismatched history $mismatch', () async {
      data.addAll(mismatch);
      await expectLater(
        service.getCompletedTrip('ride-123'),
        throwsFormatException,
      );
    });
  }

  test(
    'server failure is surfaced for retry rather than using cached completion',
    () async {
      when(() => document.get(const GetOptions(source: Source.server)))
          .thenThrow(StateError('Server unavailable'));
      await expectLater(service.getCompletedTrip('ride-123'), throwsStateError);
    },
  );
}
