part of 'ride_management_bloc.dart';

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
  }) = EnRouteToPickup;
  const factory RideManagementState.waiting({
    required RideRequest rideRequest,
    LocationData? currentLocation,
    required String rideId,
  }) = Waiting;
  const factory RideManagementState.toDestination({
    required RideRequest rideRequest,
    LocationData? currentLocation,
    required String rideId,
    double? estimatedTimeToDestination,
    Set<Polyline>? polylines,
  }) = EnRouteToDestination;
  const factory RideManagementState.completed({
    required RideRequest rideRequest,
    LocationData? currentLocation,
    required String rideId,
  }) = RideCompleted;
  const factory RideManagementState.error(String message) = RideManagementError;
}
