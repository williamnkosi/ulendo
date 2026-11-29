import 'package:test/test.dart';
import 'package:rider_app/trip_management_bloc/trip_management_state.dart';
import 'package:ulendo_models/models/active_trip.dart';
import 'package:ulendo_models/models/ride_status.dart';

ActiveTrip snapshot(RideStatus status) => ActiveTrip.fromWire({
  'rideId': 'ride-123',
  'riderId': 'rider',
  'driverId': 'driver',
  'status': status.wireValue,
  'pickup': {'latitude': 0, 'longitude': 0, 'address': 'Pickup'},
  'dropoff': {'latitude': 1, 'longitude': 2, 'address': 'Destination'},
  'driverLocation': {'latitude': 40, 'longitude': -73, 'updatedAt': 1000},
});

void main() {
  final phases = <RideStatus, Matcher>{
    RideStatus.requested: isA<TripSearching>(),
    RideStatus.offered: isA<TripOffered>(),
    RideStatus.accepted: isA<TripAccepted>(),
    RideStatus.arrived: isA<WaitingForPickup>(),
    RideStatus.inProgress: isA<TripInProgress>(),
    RideStatus.completed: isA<TripCompleted>(),
  };

  for (final entry in phases.entries) {
    test(
      '${entry.key.name} selects its phase and carries the complete snapshot',
      () {
        final trip = snapshot(entry.key);
        final state = TripManagementState.fromTrip(trip);
        expect(state, entry.value);
        expect(state.activeRideId, 'ride-123');
        expect(state.activeTrip, trip);
        expect(state.activeTrip?.pickup.address, 'Pickup');
        expect(state.activeTrip?.driverLocation?.updatedAt, 1000);
      },
    );
  }

  test('loading knows only the pointer, without inventing trip data', () {
    const state = TripLoading(rideId: 'ride-123');
    expect(state.activeRideId, 'ride-123');
    expect(state.activeTrip, isNull);
    expect(const TripRequesting().activeRideId, isNull);
    expect(const TripInitial().activeTrip, isNull);
  });

  test('errors preserve the last confirmed snapshot and assignment', () {
    final trip = snapshot(RideStatus.accepted);
    final state = TripError(
      message: 'Read denied',
      rideId: trip.rideId,
      trip: trip,
    );
    expect(state.activeTrip, trip);
    expect(state.activeRideId, trip.rideId);
  });

  test('equal backend snapshots produce value-equal states', () {
    expect(
      TripManagementState.fromTrip(snapshot(RideStatus.accepted)),
      TripManagementState.fromTrip(snapshot(RideStatus.accepted)),
    );
  });
}
