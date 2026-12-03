import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import '../services/driver_session_validation_repository.dart';
part 'driver_session_cubit.freezed.dart';

@freezed
sealed class DriverSessionState with _$DriverSessionState {
  const factory DriverSessionState.checking() = DriverSessionChecking;
  const factory DriverSessionState.ready() = DriverSessionReady;
  const factory DriverSessionState.failure() = DriverSessionFailure;
}

class DriverSessionCubit extends Cubit<DriverSessionState> {
  DriverSessionCubit(
    this._repository, {
    this.timeout = const Duration(seconds: 10),
  }) : super(const DriverSessionChecking());
  final DriverSessionValidationRepository _repository;
  final Duration timeout;
  int _generation = 0;
  bool _busy = false;
  Future<void> validate() async {
    if (_busy || isClosed) return;
    _busy = true;
    final generation = ++_generation;
    final uid = _repository.currentUid;
    emit(const DriverSessionChecking());
    try {
      final result = await _repository.validate().timeout(timeout);
      if (!_current(generation, uid)) throw StateError('Account changed');
      if (result == DriverSessionValidation.invalid) {
        await _repository.recover(uid).timeout(timeout);
        if (isClosed || generation != _generation) return;
        if (_repository.currentUid != null) throw StateError('Account changed');
      }
      if (!isClosed && generation == _generation) {
        emit(const DriverSessionReady());
      }
    } catch (_) {
      if (!isClosed && generation == _generation) {
        emit(const DriverSessionFailure());
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> signOut() async {
    if (_busy || isClosed) return;
    _busy = true;
    final generation = ++_generation;
    final uid = _repository.currentUid;
    emit(const DriverSessionChecking());
    try {
      await _repository.recover(uid).timeout(timeout);
      if (!isClosed && generation == _generation) {
        if (_repository.currentUid != null) throw StateError('Account changed');
        emit(const DriverSessionReady());
      }
    } catch (_) {
      if (!isClosed && generation == _generation) {
        emit(const DriverSessionFailure());
      }
    } finally {
      _busy = false;
    }
  }

  bool _current(int generation, String? uid) =>
      !isClosed && generation == _generation && _repository.currentUid == uid;
  @override
  Future<void> close() {
    ++_generation;
    return super.close();
  }
}
