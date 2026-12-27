import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:google_places_autocomplete_text_field/google_places_autocomplete_text_field.dart'
    show Prediction;
import 'package:ulendo_models/ulendo_models.dart';

import 'ride_location_repository.dart';

part 'ride_locations_cubit.freezed.dart';

enum RideLocationField { pickup, dropoff }

@freezed
sealed class RideLocationsState with _$RideLocationsState {
  const factory RideLocationsState.initial() = RideLocationsInitial;
  const factory RideLocationsState.locatingPickup() =
      RideLocationsLocatingPickup;
  const factory RideLocationsState.pickupLocated({required Location pickup}) =
      RideLocationsPickupLocated;
  const factory RideLocationsState.pending() = RideLocationsPending;
  const factory RideLocationsState.ready({
    required Location pickup,
    required Location dropoff,
  }) = RideLocationsReady;
  const factory RideLocationsState.failure(String message) =
      RideLocationsFailure;
}

class RideLocationsCubit extends Cubit<RideLocationsState> {
  RideLocationsCubit({required this.repository, Location? initialPickup})
    : super(_initialStateFor(initialPickup)) {
    if (initialPickup != null &&
        RideLocationRepository.isValidLocation(initialPickup)) {
      _locations[RideLocationField.pickup] = initialPickup;
      _texts[RideLocationField.pickup] = initialPickup.address;
    }
  }

  static RideLocationsState _initialStateFor(Location? initialPickup) {
    if (initialPickup != null &&
        RideLocationRepository.isValidLocation(initialPickup)) {
      return RideLocationsState.pickupLocated(pickup: initialPickup);
    }
    return const RideLocationsState.initial();
  }

  final RideLocationRepository repository;
  final _selections = <RideLocationField, Prediction>{};
  final _texts = <RideLocationField, String>{};
  final _locations = <RideLocationField, Location>{};
  int _pickupLookupGeneration = 0;

  /// Read at submission time, including before a pending UI rebuild.
  RideRequest? get request => switch (state) {
    RideLocationsInitial() => null,
    RideLocationsLocatingPickup() => null,
    RideLocationsPickupLocated() => null,
    RideLocationsPending() => null,
    RideLocationsReady(:final pickup, :final dropoff) => RideRequest(
      pickup: pickup,
      dropoff: dropoff,
    ),
    RideLocationsFailure() => null,
  };

  void textChanged(RideLocationField field, String text) {
    if (isClosed) return;
    _texts[field] = text;
    final acceptedText =
        _locations[field]?.address ?? _selections[field]?.description;
    final cancelsGpsLookup =
        field == RideLocationField.pickup &&
        state is RideLocationsLocatingPickup;
    if (acceptedText != text || cancelsGpsLookup) {
      if (field == RideLocationField.pickup) {
        _pickupLookupGeneration++;
      }
      _selections.remove(field);
      _locations.remove(field);
      emit(const RideLocationsState.pending());
    }
  }

  void selected(RideLocationField field, Prediction prediction) {
    if (isClosed) return;
    if (field == RideLocationField.pickup) {
      _pickupLookupGeneration++;
    }
    _selections[field] = prediction;
    _texts[field] = prediction.description ?? '';
    _locations.remove(field);
    emit(const RideLocationsState.pending());
  }

  void resolved(RideLocationField field, Prediction prediction) {
    if (isClosed ||
        !identical(_selections[field], prediction) ||
        _texts[field] != prediction.description) {
      return;
    }
    try {
      _locations[field] = repository.resolve(prediction);
      final pickup = _locations[RideLocationField.pickup];
      final dropoff = _locations[RideLocationField.dropoff];
      if (pickup != null && dropoff != null) {
        emit(RideLocationsState.ready(pickup: pickup, dropoff: dropoff));
      } else {
        emit(const RideLocationsState.pending());
      }
    } catch (_) {
      _locations.remove(field);
      emit(
        const RideLocationsState.failure(
          'Could not resolve this location. Please select it again.',
        ),
      );
    }
  }

  /// Populates pickup coordinates and reverse-geocoded address from device GPS.
  Future<void> useCurrentLocation() async {
    if (isClosed) return;
    final generation = ++_pickupLookupGeneration;
    _selections.remove(RideLocationField.pickup);
    _locations.remove(RideLocationField.pickup);
    emit(const RideLocationsState.locatingPickup());

    try {
      final location = await repository.resolveCurrentLocation();
      if (isClosed || generation != _pickupLookupGeneration) return;
      if (!RideLocationRepository.isValidLocation(location)) {
        emit(
          const RideLocationsState.failure(
            'Unable to get your current location. Please try again or enter it manually.',
          ),
        );
        return;
      }
      _locations[RideLocationField.pickup] = location;
      _texts[RideLocationField.pickup] = location.address;
      final dropoff = _locations[RideLocationField.dropoff];
      if (dropoff != null) {
        emit(RideLocationsState.ready(pickup: location, dropoff: dropoff));
      } else {
        emit(RideLocationsState.pickupLocated(pickup: location));
      }
    } on RiderLocationException catch (error) {
      if (isClosed || generation != _pickupLookupGeneration) return;
      _locations.remove(RideLocationField.pickup);
      emit(RideLocationsState.failure(error.message));
    } catch (_) {
      if (isClosed || generation != _pickupLookupGeneration) return;
      _locations.remove(RideLocationField.pickup);
      emit(
        const RideLocationsState.failure(
          'Unable to get your current location. Please try again or enter it manually.',
        ),
      );
    }
  }

  void lookupFailed(RideLocationField field) {
    if (isClosed) return;
    if (field == RideLocationField.pickup) {
      _pickupLookupGeneration++;
    }
    // The SDK error callback carries no lookup identity. Clear this field
    // conservatively, requiring a fresh selection before submission.
    _selections.remove(field);
    _locations.remove(field);
    emit(
      const RideLocationsState.failure(
        'Location lookup failed. Please select the location again.',
      ),
    );
  }

  @override
  Future<void> close() {
    _pickupLookupGeneration++;
    return super.close();
  }
}
