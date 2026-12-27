import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_models/models/location.dart';
import 'package:ulendo_models/models/active_trip.dart';

part 'trip_management_event.freezed.dart';

@freezed
sealed class TripManagementEvent with _$TripManagementEvent {
  const factory TripManagementEvent.dismissCompletion() =
      DismissTripCompletionEvent;
  const factory TripManagementEvent.cancel() = CancelTripEvent;
  const factory TripManagementEvent.retryOutcome() = RetryTripOutcomeEvent;
  const factory TripManagementEvent.retryTracking() = RetryTripTrackingEvent;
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
    String message, {
    @Default(false) bool onlyIfLoading,
  }) = TripWatchFailedEvent;
  const factory TripManagementEvent.focusRideFromNotification(String rideId) =
      FocusRideFromNotificationEvent;
}
