import 'package:ulendo_models/ulendo_models.dart';
import 'package:test/test.dart';

void main() {
  test('public package exports the typed trip contract', () {
    const trip = ActiveTrip(
      rideId: 'ride-123',
      riderId: 'rider',
      status: RideStatus.requested,
      pickup: Location(lat: 0, lng: 0, address: 'Pickup'),
      dropoff: Location(lat: 1, lng: 1, address: 'Destination'),
    );
    expect(trip.status.wireValue, 'requested');
    expect(trip.driverLocation, isNull);
    expect(RiderCommand.requestRide.functionName, 'requestRideFunction');
  });
}
