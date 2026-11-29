part of 'ride_management_bloc.dart';

/// Action progress is independent of the last confirmed trip phase.
@freezed
sealed class TripActionFeedback with _$TripActionFeedback {
  const factory TripActionFeedback.reconnecting() = TripActionReconnecting;
  const factory TripActionFeedback.idle() = TripActionIdle;
  const factory TripActionFeedback.submitting(RideCommand command) =
      TripActionSubmitting;
  const factory TripActionFeedback.awaitingConfirmation(RideCommand command) =
      TripActionAwaitingConfirmation;
  const factory TripActionFeedback.failure(
    RideCommand command,
    String message,
  ) = TripActionFailure;
}

@freezed
sealed class RideManagementState with _$RideManagementState {
  const factory RideManagementState.synchronizing() = Synchronizing;
  const factory RideManagementState.syncFailure(String message) = SyncFailure;
  const factory RideManagementState.offline() = Offline;
  const factory RideManagementState.changingAvailability({
    required bool goingOnline,
    LocationData? currentLocation,
  }) = AvailabilityChanging;
  const factory RideManagementState.online({LocationData? currentLocation}) =
      Online;
  const factory RideManagementState.offered({
    required RideNotificationMessage notification,
    LocationData? currentLocation,
    @Default(TripActionFeedback.idle()) TripActionFeedback action,
  }) = RideOffered;
  const factory RideManagementState.acceptanceLoading({
    required RideNotificationMessage notification,
    LocationData? currentLocation,
  }) = RideAcceptanceLoading;
  const factory RideManagementState.toPickup({
    required RideRequest rideRequest,
    LocationData? currentLocation,
    required String rideId,
    double? estimatedTimeToPickup,
    Set<Polyline>? polylines,
    @Default(TripActionFeedback.idle()) TripActionFeedback action,
  }) = EnRouteToPickup;
  const factory RideManagementState.waiting({
    required RideRequest rideRequest,
    LocationData? currentLocation,
    required String rideId,
    @Default(TripActionFeedback.idle()) TripActionFeedback action,
  }) = Waiting;
  const factory RideManagementState.toDestination({
    required RideRequest rideRequest,
    LocationData? currentLocation,
    required String rideId,
    double? estimatedTimeToDestination,
    Set<Polyline>? polylines,
    @Default(TripActionFeedback.idle()) TripActionFeedback action,
  }) = EnRouteToDestination;
  const factory RideManagementState.completed({
    required RideRequest rideRequest,
    LocationData? currentLocation,
    required String rideId,
  }) = RideCompleted;
  const factory RideManagementState.ended(RideStatus status) = RideEnded;
  const factory RideManagementState.error(String message) = RideManagementError;
}

extension RideActionFeedback on RideManagementState {
  TripActionFeedback get actionFeedback => switch (this) {
    RideOffered(:final action) => action,
    EnRouteToPickup(:final action) => action,
    Waiting(:final action) => action,
    EnRouteToDestination(:final action) => action,
    _ => const TripActionFeedback.idle(),
  };
}

extension TripActionProgress on TripActionFeedback {
  bool get isPending =>
      this is TripActionSubmitting ||
      this is TripActionAwaitingConfirmation ||
      this is TripActionReconnecting;
}
