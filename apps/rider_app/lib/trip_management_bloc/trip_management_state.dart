import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_models/models/ride_request_result.dart';

part 'trip_management_state.freezed.dart';

@freezed
sealed class TripManagementState with _$TripManagementState {
  const TripManagementState._();

  const factory TripManagementState.initial({String? activeRideId}) =
      TripInitial;
  const factory TripManagementState.requesting({String? activeRideId}) =
      TripRequesting;
  const factory TripManagementState.searching({
    String? activeRideId,
    required RideRequestResult ride,
  }) = TripSearching;
  const factory TripManagementState.accepted({
    String? activeRideId,
    required RideRequestResult ride,
  }) = TripAccepted;
  const factory TripManagementState.enRouteToPickup({
    String? activeRideId,
    required RideRequestResult ride,
  }) = DriverEnRouteToPickup;
  const factory TripManagementState.waitingForPickup({
    String? activeRideId,
    required RideRequestResult ride,
  }) = WaitingForPickup;
  const factory TripManagementState.inProgress({
    String? activeRideId,
    required RideRequestResult ride,
  }) = TripInProgress;
  const factory TripManagementState.arrivingAtDestination({
    String? activeRideId,
    required RideRequestResult ride,
  }) = DriverArrivingAtDestination;
  const factory TripManagementState.arrivedAtDestination({
    String? activeRideId,
    required RideRequestResult ride,
  }) = ArrivedAtDestination;
  const factory TripManagementState.completed({
    String? activeRideId,
    required RideRequestResult ride,
  }) = TripCompleted;
  const factory TripManagementState.rating({
    String? activeRideId,
    required RideRequestResult ride,
  }) = RatingTrip;
  const factory TripManagementState.cancelled({
    String? activeRideId,
    required RideRequestResult ride,
  }) = TripCancelled;
  const factory TripManagementState.error({
    String? activeRideId,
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
