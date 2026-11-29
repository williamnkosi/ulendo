import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_models/ulendo_models.dart';

import 'driver_details_repository.dart';

part 'driver_details_cubit.freezed.dart';

@freezed
sealed class DriverDetailsState with _$DriverDetailsState {
  const factory DriverDetailsState.loading() = DriverDetailsLoading;
  const factory DriverDetailsState.ready({DriverDetails? details}) =
      DriverDetailsReady;
  const factory DriverDetailsState.saving() = DriverDetailsSaving;
  const factory DriverDetailsState.saved(DriverDetails details) =
      DriverDetailsSaved;
  const factory DriverDetailsState.loadFailure(String message) =
      DriverDetailsLoadFailure;
  const factory DriverDetailsState.failure(String message) =
      DriverDetailsFailure;
}

class DriverDetailsCubit extends Cubit<DriverDetailsState> {
  DriverDetailsCubit(this._repository) : super(const DriverDetailsLoading());

  final DriverDetailsRepository _repository;

  Future<void> load() async {
    emit(const DriverDetailsLoading());
    try {
      final details = await _repository.load();
      if (!isClosed) emit(DriverDetailsReady(details: details));
    } catch (_) {
      if (!isClosed) {
        emit(
          const DriverDetailsLoadFailure(
            'Unable to load your driver and vehicle details. Please retry.',
          ),
        );
      }
    }
  }

  Future<void> save(Map<String, String> fields) async {
    if (state is DriverDetailsSaving ||
        state is DriverDetailsLoading ||
        state is DriverDetailsLoadFailure) {
      return;
    }
    try {
      final uid = _repository.driverId;
      final details = DriverDetails.forDriver({
        ...fields,
        'driverId': uid,
      }, uid);
      if (details == null) {
        emit(
          const DriverDetailsFailure(
            'Enter your name, make, model, colour and plate. Use up to 100 characters for your name, 50 for each vehicle detail, and 20 for the plate.',
          ),
        );
        return;
      }
      emit(const DriverDetailsSaving());
      await _repository.save(details);
      if (!isClosed) emit(DriverDetailsSaved(details));
    } catch (_) {
      if (!isClosed) {
        emit(
          const DriverDetailsFailure(
            'Unable to save your details. Your changes are still here; please retry.',
          ),
        );
      }
    }
  }
}
