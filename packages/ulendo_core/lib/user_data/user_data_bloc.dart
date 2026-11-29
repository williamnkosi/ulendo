import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_models/ulendo_models.dart';

import 'user_data_repository.dart';
import 'user_data_event.dart';
import 'user_data_state.dart';

/// Keeps read failures separate from confirmed missing profile fields.
class UserDataBloc extends Bloc<UserDataEvent, UserDataState> {
  UserDataBloc({required UserDataRepository userDataRepository})
    : _repository = userDataRepository,
      super(const UserDataState()) {
    on<UserDataLoaded>(_load);
    on<UserDataChanged>((event, emit) {
      if ((event.generation != null && event.generation != _generation) ||
          _savingGeneration == _generation) {
        return;
      }
      _profile(event.user, emit);
    });
    on<UserDataLoadFailed>((event, emit) {
      if (event.generation != _generation || _savingGeneration == _generation) {
        return;
      }
      emit(
        UserDataState(
          status: UserDataStatus.loadFailure,
          userProfile: state.userProfile,
        ),
      );
    });
    on<UserDataUpdated>(_save);
    on<UserDataCleared>((event, emit) async {
      _generation++;
      _uid = null;
      final previous = _subscription;
      _subscription = null;
      emit(const UserDataState());
      await previous?.cancel();
    });
  }

  final UserDataRepository _repository;
  StreamSubscription<UserModel?>? _subscription;
  String? _uid;
  int _generation = 0;
  int? _savingGeneration;

  Future<void> _load(UserDataLoaded event, Emitter<UserDataState> emit) async {
    final generation = ++_generation;
    final previousProfile = _uid == event.uid ? state.userProfile : null;
    _uid = event.uid;
    emit(
      UserDataState(
        status: UserDataStatus.loading,
        userProfile: previousProfile,
      ),
    );
    final previous = _subscription;
    _subscription = null;
    await previous?.cancel();
    if (isClosed || emit.isDone || generation != _generation) return;
    try {
      _subscription = _repository
          .watchUser(event.uid)
          .listen(
            (user) {
              if (!isClosed) add(UserDataChanged(user, generation: generation));
            },
            onError: (Object _) {
              if (!isClosed) add(UserDataLoadFailed(generation));
            },
          );
    } catch (_) {
      if (!isClosed) add(UserDataLoadFailed(generation));
    }
  }

  void _profile(UserModel? user, Emitter<UserDataState> emit) {
    if (user != null && user.uid != _uid) {
      emit(
        UserDataState(
          status: UserDataStatus.loadFailure,
          userProfile: state.userProfile,
        ),
      );
      return;
    }
    final incomplete =
        user == null ||
        user.firstName.trim().isEmpty ||
        user.lastName.trim().isEmpty ||
        user.phoneNumber.trim().isEmpty;
    emit(
      UserDataState(
        status: incomplete ? UserDataStatus.incomplete : UserDataStatus.success,
        userProfile: user,
      ),
    );
  }

  Future<void> _save(UserDataUpdated event, Emitter<UserDataState> emit) async {
    if (event.uid != _uid || _savingGeneration == _generation) return;
    final generation = _generation;
    _savingGeneration = generation;
    final previousProfile = state.userProfile;
    emit(
      UserDataState(
        status: UserDataStatus.saving,
        userProfile: previousProfile,
      ),
    );
    try {
      final updated = await (() async {
        await _repository.updateUser(
          uid: event.uid,
          firstName: event.firstName,
          lastName: event.lastName,
          phoneNumber: event.phoneNumber,
          profileImageUrl: event.profileImageUrl,
        );
        return _repository.getUser(event.uid);
      })().timeout(const Duration(seconds: 15));
      if (emit.isDone || generation != _generation) return;
      if (updated == null) {
        throw StateError('Saved profile could not be confirmed');
      }
      _profile(updated, emit);
    } catch (_) {
      if (!emit.isDone && generation == _generation) {
        emit(
          UserDataState(
            status: UserDataStatus.failure,
            userProfile: previousProfile,
          ),
        );
      }
    } finally {
      if (_savingGeneration == generation) _savingGeneration = null;
    }
  }

  @override
  Future<void> close() async {
    _generation++;
    await _subscription?.cancel();
    await super.close();
  }
}
