import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_models/models/active_trip.dart';
import 'package:ulendo_models/models/ride_status.dart';

part 'trip_management_state.freezed.dart';

@freezed
sealed class TripManagementState with _$TripManagementState {
  const TripManagementState._();

  const factory TripManagementState.initial() = TripInitial;
  const factory TripManagementState.requesting() = TripRequesting;
  const factory TripManagementState.loading({required String rideId}) =
      TripLoading;
  const factory TripManagementState.searching({required ActiveTrip trip}) =
      TripSearching;
  const factory TripManagementState.offered({required ActiveTrip trip}) =
      TripOffered;
  const factory TripManagementState.accepted({required ActiveTrip trip}) =
      TripAccepted;
  const factory TripManagementState.waitingForPickup({
    required ActiveTrip trip,
  }) = WaitingForPickup;
  const factory TripManagementState.inProgress({required ActiveTrip trip}) =
      TripInProgress;
  const factory TripManagementState.completed({required ActiveTrip trip}) =
      TripCompleted;
  const factory TripManagementState.ended({required ActiveTrip trip}) =
      TripEnded;
  const factory TripManagementState.cancelling({required ActiveTrip trip}) =
      TripCancelling;
  const factory TripManagementState.error({
    required String message,
    @Default(false) bool canRetryOutcome,
    @Default(false) bool canRetryTracking,
    String? rideId,
    ActiveTrip? trip,
  }) = TripError;

  static TripManagementState fromTrip(ActiveTrip trip) => switch (trip.status) {
    RideStatus.requested => TripSearching(trip: trip),
    RideStatus.offered => TripOffered(trip: trip),
    RideStatus.accepted => TripAccepted(trip: trip),
    RideStatus.arrived => WaitingForPickup(trip: trip),
    RideStatus.inProgress => TripInProgress(trip: trip),
    RideStatus.completed => TripCompleted(trip: trip),
    RideStatus.cancelled ||
    RideStatus.expired ||
    RideStatus.declined => TripEnded(trip: trip),
  };

  ActiveTrip? get activeTrip => switch (this) {
    TripInitial() || TripRequesting() || TripLoading() => null,
    TripSearching(:final trip) => trip,
    TripOffered(:final trip) => trip,
    TripAccepted(:final trip) => trip,
    WaitingForPickup(:final trip) => trip,
    TripInProgress(:final trip) => trip,
    TripCompleted(:final trip) => trip,
    TripEnded(:final trip) || TripCancelling(:final trip) => trip,
    TripError(:final trip) => trip,
  };

  String? get activeRideId => switch (this) {
    TripLoading(:final rideId) => rideId,
    TripError(:final rideId, :final trip) => rideId ?? trip?.rideId,
    _ => activeTrip?.rideId,
  };
}
