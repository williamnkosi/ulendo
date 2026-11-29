import 'package:equatable/equatable.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:ulendo_models/models/location.dart';
import 'package:ulendo_models/models/ride_request_result.dart';
import 'package:ulendo_models/models/rider_command.dart';

/// Supported rider commands for the happy-path milestone.
/// Live trip tracking will use database streams, not additional callables.
/// Cancellation and ratings are deferred; completion belongs to the driver.
abstract class TripManagementRepository extends Equatable {
  /// Request a new trip
  Future<RideRequestResult> requestTrip({
    required Location pickup,
    required Location dropoff,
  });
}

/// Concrete implementation of TripManagementRepository
class TripManagementRepositoryImpl extends TripManagementRepository {
  final FirebaseFunctions _functions;

  TripManagementRepositoryImpl({FirebaseFunctions? functions})
    : _functions = functions ?? FirebaseFunctions.instance;

  @override
  List<Object?> get props => [_functions];

  @override
  Future<RideRequestResult> requestTrip({
    required Location pickup,
    required Location dropoff,
  }) async {
    try {
      final callable = _functions.httpsCallable(
        RiderCommand.requestRide.functionName,
      );
      final response = await callable.call({
        'pickup': {
          'latitude': pickup.lat,
          'longitude': pickup.lng,
          'address': pickup.address,
        },
        'dropoff': {
          'latitude': dropoff.lat,
          'longitude': dropoff.lng,
          'address': dropoff.address,
        },
      });

      return RideRequestResult.fromWire(response.data);
    } catch (e) {
      throw Exception('Failed to request trip: $e');
    }
  }
}
