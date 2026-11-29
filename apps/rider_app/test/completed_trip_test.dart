// Firestore's sealed SDK types are mocked only at the repository boundary.
// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_models/models/ride_status.dart';

class MockFirestore extends Mock implements FirebaseFirestore {}

class MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class MockDocument extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class MockSnapshot extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

class MockAuth extends Mock implements FirebaseAuth {}

class MockUser extends Mock implements User {}

class MockFunctions extends Mock implements FirebaseFunctions {}

void main() {
  late TripManagementRepositoryImpl repository;
  late MockSnapshot snapshot;
  late MockDocument document;
  late Map<String, dynamic> data;

  setUp(() {
    final firestore = MockFirestore();
    final collection = MockCollection();
    document = MockDocument();
    snapshot = MockSnapshot();
    final auth = MockAuth();
    final user = MockUser();
    when(() => auth.currentUser).thenReturn(user);
    when(() => user.uid).thenReturn('rider');
    when(() => firestore.collection('rides')).thenReturn(collection);
    when(() => collection.doc('ride-123')).thenReturn(document);
    when(() => document.get(const GetOptions(source: Source.server)))
        .thenAnswer((_) async => snapshot);
    data = {
      'rideId': 'ride-123',
      'riderId': 'rider',
      'driverId': 'driver',
      'status': 'completed',
      'pickup': {'latitude': 0, 'longitude': 0, 'address': 'Pickup'},
      'dropoff': {'latitude': 1, 'longitude': 1, 'address': 'Destination'},
    };
    when(() => snapshot.data()).thenAnswer((_) => data);
    repository = TripManagementRepositoryImpl(
      functions: MockFunctions(),
      firestore: firestore,
      auth: auth,
    );
  });

  test('reads the saved completion from the server', () async {
    final trip = await repository.getCompletedTrip(rideId: 'ride-123');
    expect(trip.status, RideStatus.completed);
    expect(trip.driverLocation, isNull);
    verify(() => document.get(const GetOptions(source: Source.server)))
        .called(1);
  });

  for (final field in ['rideId', 'riderId', 'status']) {
    test('rejects history with an unexpected $field', () async {
      data[field] = field == 'status' ? 'in_progress' : 'other';
      await expectLater(
        repository.getCompletedTrip(rideId: 'ride-123'),
        throwsFormatException,
      );
    });
  }

  test('missing history does not become a completed ride', () async {
    when(() => snapshot.data()).thenReturn(null);
    await expectLater(
      repository.getCompletedTrip(rideId: 'ride-123'),
      throwsFormatException,
    );
  });
}

