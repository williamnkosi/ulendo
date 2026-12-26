import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_models/ulendo_models.dart';

import 'ride_history_repository.dart';

part 'ride_history_cubit.freezed.dart';

@freezed
sealed class RideHistoryState with _$RideHistoryState {
  const factory RideHistoryState.initial() = RideHistoryInitial;
  const factory RideHistoryState.loading() = RideHistoryLoading;
  const factory RideHistoryState.loaded(List<RideHistoryItem> rides) =
      RideHistoryLoaded;
  const factory RideHistoryState.failure(String message) = RideHistoryFailure;
}

class RideHistoryCubit extends Cubit<RideHistoryState> {
  RideHistoryCubit({
    required RideHistoryRepository repository,
    required RideHistoryRole role,
    int limit = 25,
  }) : this._(repository, role, limit);

  RideHistoryCubit._(this._repository, this._role, this._limit)
    : super(const RideHistoryState.initial());

  final RideHistoryRepository _repository;
  final RideHistoryRole _role;
  final int _limit;

  StreamSubscription<List<RideHistoryItem>>? _subscription;
  String? _uid;
  int _generation = 0;

  Future<void> watch(String uid) async {
    final trimmed = uid.trim();
    if (isClosed || trimmed.isEmpty) return;
    _uid = trimmed;
    final generation = ++_generation;
    emit(const RideHistoryState.loading());

    final previous = _subscription;
    _subscription = null;
    await previous?.cancel();
    if (isClosed || generation != _generation) return;

    try {
      _subscription = _repository
          .watchCompletedRides(uid: trimmed, role: _role, limit: _limit)
          .listen(
            (rides) {
              if (isClosed || generation != _generation) return;
              emit(RideHistoryState.loaded(rides));
            },
            onError: (Object _) {
              if (isClosed || generation != _generation) return;
              emit(
                const RideHistoryState.failure(
                  'Unable to load ride history. Please try again.',
                ),
              );
            },
          );
    } catch (_) {
      if (isClosed || generation != _generation) return;
      emit(
        const RideHistoryState.failure(
          'Unable to load ride history. Please try again.',
        ),
      );
    }
  }

  Future<void> retry() async {
    final uid = _uid;
    if (uid == null) return;
    await watch(uid);
  }

  @override
  Future<void> close() async {
    _generation++;
    await _subscription?.cancel();
    return super.close();
  }
}
