import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import '../services/driver_gps_repository.dart';

part 'driver_gps_cubit.freezed.dart';

@freezed
sealed class DriverGpsState with _$DriverGpsState {
  const factory DriverGpsState.checking() = DriverGpsChecking;
  const factory DriverGpsState.available() = DriverGpsAvailable;
  const factory DriverGpsState.unavailable() = DriverGpsUnavailable;
  const factory DriverGpsState.failure() = DriverGpsFailure;
}

class DriverGpsCubit extends Cubit<DriverGpsState> {
  DriverGpsCubit(this._repository) : super(const DriverGpsChecking());
  final DriverGpsRepository _repository;
  StreamSubscription<bool>? _subscription;
  int _generation = 0;

  void start() {
    if (_subscription != null) return;
    try {
      _subscription = _repository.watchEnabled().listen(
        (enabled) {
          _generation++;
          if (!isClosed) {
            emit(
              enabled
                  ? const DriverGpsAvailable()
                  : const DriverGpsUnavailable(),
            );
          }
        },
        onError: (Object _) {
          _generation++;
          if (!isClosed) emit(const DriverGpsFailure());
        },
      );
    } catch (_) {
      emit(const DriverGpsFailure());
    }
    refresh();
  }

  Future<void> refresh() async {
    if (isClosed) return;
    final generation = ++_generation;
    try {
      final enabled = await _repository.isEnabled();
      if (!isClosed && generation == _generation) {
        emit(
          enabled ? const DriverGpsAvailable() : const DriverGpsUnavailable(),
        );
      }
    } catch (_) {
      if (!isClosed && generation == _generation) {
        emit(const DriverGpsFailure());
      }
    }
  }

  Future<void> openSettings() async {
    try {
      if (!await _repository.openSettings() && !isClosed) {
        emit(const DriverGpsFailure());
      }
    } catch (_) {
      if (!isClosed) emit(const DriverGpsFailure());
    }
  }

  @override
  Future<void> close() async {
    _generation++;
    await _subscription?.cancel();
    return super.close();
  }
}
