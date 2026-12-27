import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_models/ulendo_models.dart';

import 'ride_location_repository.dart';

part 'rider_home_map_cubit.freezed.dart';

@freezed
sealed class RiderHomeMapState with _$RiderHomeMapState {
  const factory RiderHomeMapState.initial() = RiderHomeMapInitial;
  const factory RiderHomeMapState.loading() = RiderHomeMapLoading;
  const factory RiderHomeMapState.located({required Location location}) =
      RiderHomeMapLocated;
  const factory RiderHomeMapState.unavailable({
    required RiderLocationFailureReason reason,
    required String message,
  }) = RiderHomeMapUnavailable;
}

class RiderHomeMapCubit extends Cubit<RiderHomeMapState> {
  RiderHomeMapCubit({required this._repository})
    : super(const RiderHomeMapState.initial());

  final RideLocationRepository _repository;
  StreamSubscription<RiderCoordinates>? _positionSubscription;
  int _generation = 0;
  int _streamUpdateGeneration = 0;

  Location? get currentLocation => switch (state) {
    RiderHomeMapLocated(:final location) => location,
    _ => null,
  };

  /// Fetches the rider's current GPS position and starts live map tracking.
  Future<void> loadCurrentLocation() async {
    if (isClosed) return;
    final generation = ++_generation;
    if (state is! RiderHomeMapLocated) {
      emit(const RiderHomeMapState.loading());
    }

    try {
      final location = await _repository.resolveCurrentLocation();
      if (isClosed || generation != _generation) return;
      if (!RideLocationRepository.isValidLocation(location)) {
        await _cancelStream();
        emit(
          const RiderHomeMapState.unavailable(
            reason: RiderLocationFailureReason.unavailable,
            message: 'Unable to determine your location. You can still enter your pickup manually.',
          ),
        );
        return;
      }
      emit(RiderHomeMapState.located(location: location));
      _ensureStreamStarted(generation);
    } on RiderLocationException catch (error) {
      if (isClosed || generation != _generation) return;
      await _cancelStream();
      emit(
        RiderHomeMapState.unavailable(
          reason: error.reason,
          message: error.message,
        ),
      );
    } catch (_) {
      if (isClosed || generation != _generation) return;
      await _cancelStream();
      emit(
        const RiderHomeMapState.unavailable(
          reason: RiderLocationFailureReason.unavailable,
          message: 'Unable to determine your location. You can still enter your pickup manually.',
        ),
      );
    }
  }

  void _ensureStreamStarted(int generation) {
    if (_positionSubscription != null || isClosed) return;
    try {
      _positionSubscription = _repository.watchCoordinates().listen(
        (coords) => unawaited(_handleStreamUpdate(coords, generation)),
        onError: (Object _) {
          // Keep the last known location on transient stream errors.
        },
      );
    } catch (_) {
      // One-shot location remains usable even if live streaming is unavailable.
    }
  }

  Future<void> _handleStreamUpdate(
    RiderCoordinates coords,
    int generation,
  ) async {
    if (isClosed || generation != _generation) return;
    final updateGeneration = ++_streamUpdateGeneration;
    final current = currentLocation;
    final placeholderAddress =
        current?.address ??
        RideLocationRepository.formatFallbackAddress(coords.lat, coords.lng);
    emit(
      RiderHomeMapState.located(
        location: Location(
          lat: coords.lat,
          lng: coords.lng,
          address: placeholderAddress,
        ),
      ),
    );
    try {
      final address = await _repository.resolveAddress(coords.lat, coords.lng);
      if (isClosed ||
          generation != _generation ||
          updateGeneration != _streamUpdateGeneration) {
        return;
      }
      emit(
        RiderHomeMapState.located(
          location: Location(
            lat: coords.lat,
            lng: coords.lng,
            address: address,
          ),
        ),
      );
    } catch (_) {
      // Keep the updated coordinates with the existing/fallback address.
    }
  }

  Future<void> _cancelStream() async {
    final subscription = _positionSubscription;
    _positionSubscription = null;
    await subscription?.cancel();
  }

  @override
  Future<void> close() async {
    _generation++;
    _streamUpdateGeneration++;
    await _cancelStream();
    return super.close();
  }
}
