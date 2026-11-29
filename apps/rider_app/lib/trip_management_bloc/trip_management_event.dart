import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_models/models/location.dart';
import 'package:ulendo_models/models/active_trip.dart';

part 'trip_management_event.freezed.dart';

@freezed
sealed class TripManagementEvent with _$TripManagementEvent {
  const factory TripManagementEvent.request({
    required Location pickup,
    required Location dropoff,
  }) = RequestTripEvent;
  const factory TripManagementEvent.activeRideIdChanged(String? rideId) =
      ActiveRideIdChangedEvent;
  const factory TripManagementEvent.assignmentWatchFailed(String message) =
      AssignmentWatchFailedEvent;
  const factory TripManagementEvent.tripSnapshot(
    String rideId,
    ActiveTrip? trip,
  ) = TripSnapshotEvent;
  const factory TripManagementEvent.tripWatchFailed(
    String rideId,
    String message,
  ) = TripWatchFailedEvent;
  const factory TripManagementEvent.accepted() = TripAcceptedEvent;
  const factory TripManagementEvent.arrivingAtPickup() =
      DriverArrivingAtPickupEvent;
  const factory TripManagementEvent.arrivedAtPickup() =
      DriverArrivedAtPickupEvent;
  const factory TripManagementEvent.pickedUp() = PassengerPickedUpEvent;
  const factory TripManagementEvent.arrivingAtDestination() =
      DriverArrivingAtDestinationEvent;
  const factory TripManagementEvent.arrivedAtDestination() =
      DriverArrivedAtDestinationEvent;
  const factory TripManagementEvent.complete() = CompleteTripEvent;
  const factory TripManagementEvent.cancel() = CancelTripEvent;
  const factory TripManagementEvent.updateDriverLocation() =
      UpdateDriverLocationEvent;
  const factory TripManagementEvent.updateEstimatedTime() =
      UpdateEstimatedTimeEvent;
  const factory TripManagementEvent.rate() = RateTripEvent;
}
