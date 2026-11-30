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
  const factory DriverRegistrationState.ready() = RegistrationReady;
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
    emit(const RegistrationLoading());
    try {
      final data = await _repository.load();
      if (isClosed) return;
      emit(
        data.enrolled || data.hasActiveRide
            ? const RegistrationReady()
            : RegistrationEditing(Map.unmodifiable(data.fields), data.step),
      );
    } catch (_) {
      if (!isClosed) emit(const RegistrationLoadFailure());
    }
  }

  void change(Map<String, String> fields, int step) {
    if (state is! RegistrationEditing) return;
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
    if (current is! RegistrationEditing) return;
    for (final key in labels.keys) {
      if (validate(key, current.fields[key] ?? '') != null) {
        emit(current.copyWith(error: 'Check ${labels[key]}.'));
        return;
      }
    }
    _timer?.cancel();
    _revision++;
    emit(RegistrationSubmitting(current.fields));
    try {
      await _writes;
      await _repository.submit({
        for (final entry in current.fields.entries)
          entry.key: entry.value.trim(),
      });
      if (!isClosed) emit(const RegistrationReady());
    } catch (error) {
      if (!isClosed) {
        emit(
          RegistrationEditing(
            current.fields,
            2,
            error: error is FirebaseFunctionsException
                ? error.message ??
                      'Unable to finish registration. Please retry.'
                : 'Unable to finish registration. Your entries are still here. Please retry.',
          ),
        );
      }
    }
  }

  @override
  Future<void> close() async {
    if (isClosed) return;
    _timer?.cancel();
    final current = state;
    if (current is RegistrationEditing) {
      try {
        await _writes;
        await _repository.saveDraft(current.fields, current.step);
      } catch (_) {
        /* Already surfaced during editing. */
      }
    }
    return super.close();
  }
}
