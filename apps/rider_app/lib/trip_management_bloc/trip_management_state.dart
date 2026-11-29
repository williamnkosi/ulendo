import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_models/models/ride_request_result.dart';

part 'trip_management_state.freezed.dart';

@freezed
sealed class TripManagementState with _$TripManagementState {
  const TripManagementState._();

  const factory TripManagementState.initial() = TripInitial;
  const factory TripManagementState.requesting() = TripRequesting;
  const factory TripManagementState.searching({
    required RideRequestResult ride,
  }) = TripSearching;
  const factory TripManagementState.accepted({
    required RideRequestResult ride,
  }) = TripAccepted;
  const factory TripManagementState.enRouteToPickup({
    required RideRequestResult ride,
  }) = DriverEnRouteToPickup;
  const factory TripManagementState.waitingForPickup({
    required RideRequestResult ride,
  }) = WaitingForPickup;
  const factory TripManagementState.inProgress({
    required RideRequestResult ride,
  }) = TripInProgress;
  const factory TripManagementState.arrivingAtDestination({
    required RideRequestResult ride,
  }) = DriverArrivingAtDestination;
  const factory TripManagementState.arrivedAtDestination({
    required RideRequestResult ride,
  }) = ArrivedAtDestination;
  const factory TripManagementState.completed({
    required RideRequestResult ride,
  }) = TripCompleted;
  const factory TripManagementState.rating({required RideRequestResult ride}) =
      RatingTrip;
  const factory TripManagementState.cancelled({
    required RideRequestResult ride,
  }) = TripCancelled;
  const factory TripManagementState.error({
    required String message,
    RideRequestResult? ride,
  }) = TripError;

  /// Ride data belongs to the emitted state, including an active-trip error.
  RideRequestResult? get currentRide => switch (this) {
    TripInitial() || TripRequesting() => null,
    TripSearching(:final ride) => ride,
    TripAccepted(:final ride) => ride,
    DriverEnRouteToPickup(:final ride) => ride,
    WaitingForPickup(:final ride) => ride,
    TripInProgress(:final ride) => ride,
    DriverArrivingAtDestination(:final ride) => ride,
    ArrivedAtDestination(:final ride) => ride,
    TripCompleted(:final ride) => ride,
    RatingTrip(:final ride) => ride,
    TripCancelled(:final ride) => ride,
    TripError(:final ride) => ride,
  };
}
