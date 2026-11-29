part of 'ride_management_bloc.dart';

@freezed
sealed class RideManagementEvent with _$RideManagementEvent {
  const factory RideManagementEvent.goOnline() = GoOnlineEvent;
  const factory RideManagementEvent.goOffline() = GoOfflineEvent;
  const factory RideManagementEvent.decline() = DeclineRideEvent;
  const factory RideManagementEvent.accept() = AcceptRideEvent;
  const factory RideManagementEvent.arrive() = ArrivedAtPickupEvent;
  const factory RideManagementEvent.start() = PassengerPickedUpEvent;
  const factory RideManagementEvent.complete() = CompleteRideEvent;
  const factory RideManagementEvent.updateLocation(
    LocationData currentLocation,
  ) = UpdateLocationEvent;
  const factory RideManagementEvent.dismissEnded() = DismissEndedEvent;
  const factory RideManagementEvent.retryTracking() = RetryTrackingEvent;
  const factory RideManagementEvent.retrySync() = RetrySyncEvent;
  const factory RideManagementEvent.dismissActionFeedback() =
      DismissActionFeedbackEvent;
  const factory RideManagementEvent.sessionChanged(
    DriverSession session,
    int revision,
  ) = _SessionChanged;
  const factory RideManagementEvent.syncFailed(String message, int revision) =
      _SyncFailed;
}
