import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_models/ulendo_models.dart';

void main() {
  const pickup = Location(lat: -15, lng: 28, address: 'Pickup');
  const dropoff = Location(lat: -16, lng: 29, address: 'Dropoff');

  Map<Object?, Object?> successfulResponse() => {
    'rideId': 'ride-123',
    'status': 'offered',
  };

  test(
    'sends backend coordinates and returns typed ride identity and status',
    () async {
      final callable = _FakeCallable(response: successfulResponse());
      final functions = _FakeFunctions(callable);
      final repository = TripManagementRepositoryImpl(functions: functions);

      final result = await repository.requestTrip(
        pickup: pickup,
        dropoff: dropoff,
      );

      expect(functions.calledName, 'requestRideFunction');
      expect(callable.parameters, {
        'pickup': {'latitude': -15.0, 'longitude': 28.0, 'address': 'Pickup'},
        'dropoff': {'latitude': -16.0, 'longitude': 29.0, 'address': 'Dropoff'},
      });
      expect(result.rideId, 'ride-123');
      expect(result.status, RideStatus.offered);
      expect(callable.callCount, 1);
    },
  );

  test(
    'cancellation sends the ride identity and validates its outcome',
    () async {
      final callable = _FakeCallable(
        response: {'rideId': 'ride-123', 'status': 'cancelled'},
      );
      final functions = _FakeFunctions(callable);
      final repository = TripManagementRepositoryImpl(functions: functions);
      await repository.cancelTrip(rideId: 'ride-123');
      expect(functions.calledName, 'cancelRideFunction');
      expect(callable.parameters, {'rideId': 'ride-123'});
    },
  );

  for (final response in [
    {'rideId': 'other', 'status': 'cancelled'},
    {'rideId': 'ride-123', 'status': 'accepted'},
  ]) {
    test('cancellation rejects mismatched acknowledgement $response', () async {
      final repository = TripManagementRepositoryImpl(
        functions: _FakeFunctions(_FakeCallable(response: response)),
      );
      await expectLater(
        repository.cancelTrip(rideId: 'ride-123'),
        throwsFormatException,
      );
    });
  }

  for (final response in <Object?>[
    null,
    'invalid',
    {...successfulResponse()}..remove('rideId'),
    {...successfulResponse()}..remove('status'),
    {...successfulResponse(), 'rideId': ''},
    {...successfulResponse(), 'status': 'accepted'},
    {...successfulResponse(), 'status': 'unknown'},
    {'success': true, 'rideId': 'ride-123'},
  ]) {
    test('rejects malformed or unsuccessful response: $response', () async {
      final repository = TripManagementRepositoryImpl(
        functions: _FakeFunctions(_FakeCallable(response: response)),
      );

      await expectLater(
        repository.requestTrip(pickup: pickup, dropoff: dropoff),
        throwsA(isA<Exception>()),
      );
    });
  }

  test('no available driver returns a valid requested status', () async {
    final repository = TripManagementRepositoryImpl(
      functions: _FakeFunctions(
        _FakeCallable(response: {'rideId': 'ride-123', 'status': 'requested'}),
      ),
    );
    final result = await repository.requestTrip(
      pickup: pickup,
      dropoff: dropoff,
    );
    expect(result.rideId, 'ride-123');
    expect(result.status, RideStatus.requested);
  });

  test(
    'reports callable failure without returning a successful request',
    () async {
      final callable = _FakeCallable(
        error: FirebaseFunctionsException(
          code: 'failed-precondition',
          message: 'You already have an active ride.',
        ),
      );
      final repository = TripManagementRepositoryImpl(
        functions: _FakeFunctions(callable),
      );

      await expectLater(
        repository.requestTrip(pickup: pickup, dropoff: dropoff),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'message',
            contains('You already have an active ride.'),
          ),
        ),
      );
      expect(callable.callCount, 1);
    },
  );
}

class _FakeFunctions implements FirebaseFunctions {
  _FakeFunctions(this.callable);

  final HttpsCallable callable;
  String? calledName;

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) {
    calledName = name;
    return callable;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCallable implements HttpsCallable {
  _FakeCallable({this.response, this.error});

  final Object? response;
  final Exception? error;
  Object? parameters;
  int callCount = 0;

  @override
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async {
    this.parameters = parameters;
    callCount++;
    if (error != null) throw error!;
    return _FakeResult<T>(response as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeResult<T> implements HttpsCallableResult<T> {
  _FakeResult(this.data);

  @override
  final T data;
}
