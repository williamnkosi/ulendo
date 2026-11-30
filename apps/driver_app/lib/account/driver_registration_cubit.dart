import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import 'driver_registration_repository.dart';

part 'driver_registration_cubit.freezed.dart';

@freezed
sealed class DriverRegistrationState with _$DriverRegistrationState {
  const factory DriverRegistrationState.loading() = RegistrationLoading;
  const factory DriverRegistrationState.loadFailure() = RegistrationLoadFailure;
  const factory DriverRegistrationState.editing(
    Map<String, String> fields,
    int step, {
    String? error,
    @Default(false) bool draftSaved,
  }) = RegistrationEditing;
  const factory DriverRegistrationState.submitting(Map<String, String> fields) =
      RegistrationSubmitting;
  const factory DriverRegistrationState.failure(
    Map<String, String> fields,
    String message,
  ) = RegistrationFailure;
  const factory DriverRegistrationState.confirmed() = RegistrationConfirmed;
  const factory DriverRegistrationState.ready({
    @Default(false) bool recoveringRide,
    @Default(true) bool enrolled,
  }) = RegistrationReady;
}

class DriverRegistrationCubit extends Cubit<DriverRegistrationState> {
  DriverRegistrationCubit(this._repository)
    : super(const RegistrationLoading());
  final DriverRegistrationRepository _repository;
  Timer? _timer;
  Future<void> _writes = Future.value();
  int _revision = 0;
  static const labels = {
    'firstName': 'First name',
    'lastName': 'Last name',
    'phoneNumber': 'Phone number',
    'vehicleMake': 'Vehicle make',
    'vehicleModel': 'Vehicle model',
    'vehicleYear': 'Vehicle year',
    'vehicleColor': 'Vehicle colour',
    'plate': 'Number plate',
  };
  static int limit(String key) => switch (key) {
    'firstName' => 50,
    'lastName' => 49,
    'phoneNumber' => 32,
    'vehicleYear' => 4,
    'plate' => 20,
    _ => 50,
  };
  static String? validate(String key, String value) {
    final text = value.trim();
    if (text.isEmpty) return 'Required';
    if (text.length > limit(key)) return 'Too long';
    if (key == 'phoneNumber' &&
        (!RegExp(r'^\+?[0-9 ()-]{7,32}$').hasMatch(text) ||
            text.replaceAll(RegExp(r'\D'), '').length < 7)) {
      return 'Enter a valid phone number';
    }
    if (key == 'vehicleYear') {
      final year = int.tryParse(text);
      if (!RegExp(r'^\d{4}$').hasMatch(text) ||
          year == null ||
          year < 1900 ||
          year > DateTime.now().year + 1) {
        return 'Enter a valid year';
      }
    }
    return null;
  }

  Future<void> load() async {
    if (state is RegistrationSubmitting || state is RegistrationConfirmed) {
      return;
    }
    emit(const RegistrationLoading());
    try {
      final data = await _repository.load();
      if (isClosed) return;
      emit(
        data.enrolled || data.hasActiveRide
            ? RegistrationReady(
                recoveringRide: data.hasActiveRide,
                enrolled: data.enrolled,
              )
            : RegistrationEditing(Map.unmodifiable(data.fields), data.step),
      );
    } catch (_) {
      if (!isClosed) emit(const RegistrationLoadFailure());
    }
  }

  void change(Map<String, String> fields, int step) {
    if (state is! RegistrationEditing && state is! RegistrationFailure) return;
    final revision = ++_revision;
    final snapshot = Map<String, String>.unmodifiable(fields);
    emit(RegistrationEditing(snapshot, step));
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 350), () {
      _writes = _writes.then((_) async {
        try {
          await _repository.saveDraft(snapshot, step);
          if (!isClosed &&
              revision == _revision &&
              state is RegistrationEditing) {
            emit(RegistrationEditing(snapshot, step, draftSaved: true));
          }
        } catch (_) {
          if (!isClosed &&
              revision == _revision &&
              state is RegistrationEditing) {
            emit(
              RegistrationEditing(
                snapshot,
                step,
                error: 'Draft not saved. Keep the app open and check your connection.',
              ),
            );
          }
        }
      });
    });
  }

  Future<void> submit() async {
    final current = state;
    final fields = switch (current) {
      RegistrationEditing(:final fields) ||
      RegistrationFailure(:final fields) => fields,
      _ => null,
    };
    if (fields == null) return;
    for (final key in labels.keys) {
      if (validate(key, fields[key] ?? '') != null) {
        emit(RegistrationEditing(fields, 2, error: 'Check ${labels[key]}.'));
        return;
      }
    }
    _timer?.cancel();
    _revision++;
    emit(RegistrationSubmitting(fields));
    try {
      await _writes;
      await _repository.submit({
        for (final entry in fields.entries) entry.key: entry.value.trim(),
      });
      if (isClosed) return;
      // Recheck server readiness: a callable reply alone is not the Home gate.
      final confirmation = await _repository.load();
      if (!confirmation.enrolled) {
        throw StateError('Enrollment is not yet confirmed');
      }
      if (!isClosed) emit(const RegistrationConfirmed());
    } catch (error) {
      if (!isClosed) {
        emit(
          RegistrationFailure(
            fields,
            error is FirebaseFunctionsException
                ? error.message ??
                      'Unable to finish registration. Please retry.'
                : 'Unable to finish registration. Your entries are still here. Please retry.',
          ),
        );
      }
    }
  }

  void continueToHome() {
    if (state is RegistrationConfirmed) emit(const RegistrationReady());
  }

  @override
  Future<void> close() async {
    if (isClosed) return;
    _timer?.cancel();
    final current = state;
    final draft = switch (current) {
      RegistrationEditing(:final fields, :final step) => (fields, step),
      RegistrationFailure(:final fields) => (fields, 2),
      _ => null,
    };
    if (draft != null) {
      try {
        await _writes;
        await _repository.saveDraft(draft.$1, draft.$2);
      } catch (_) {
        /* Already surfaced during editing. */
      }
    }
    return super.close();
  }
}
