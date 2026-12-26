import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_core/user_data/user_data_repository.dart';
import 'package:ulendo_models/ulendo_models.dart';

part 'profile_edit_cubit.freezed.dart';

@freezed
sealed class ProfileEditState with _$ProfileEditState {
  const factory ProfileEditState.idle() = ProfileEditIdle;
  const factory ProfileEditState.saving() = ProfileEditSaving;
  const factory ProfileEditState.success(UserModel profile) =
      ProfileEditSuccess;
  const factory ProfileEditState.failure(String message) = ProfileEditFailure;
}

class ProfileEditCubit extends Cubit<ProfileEditState> {
  ProfileEditCubit({
    required UserDataRepository userDataRepository,
    Duration timeout = const Duration(seconds: 15),
  }) : this._(userDataRepository, timeout);

  ProfileEditCubit._(this._userDataRepository, this._timeout)
    : super(const ProfileEditState.idle());

  final UserDataRepository _userDataRepository;
  final Duration _timeout;

  Future<void> saveProfile({
    required String uid,
    required String firstName,
    required String lastName,
    required String phoneNumber,
    String? profileImageUrl,
  }) async {
    if (isClosed || state is ProfileEditSaving) return;
    emit(const ProfileEditState.saving());
    try {
      final updated = await (() async {
        await _userDataRepository.updateUser(
          uid: uid,
          firstName: firstName.trim(),
          lastName: lastName.trim(),
          phoneNumber: phoneNumber.trim(),
          profileImageUrl: profileImageUrl,
        );
        return _userDataRepository.getUser(uid);
      })().timeout(_timeout);
      if (isClosed) return;
      if (updated == null) {
        throw StateError('Saved profile could not be confirmed');
      }
      emit(ProfileEditState.success(updated));
    } catch (_) {
      if (isClosed) return;
      emit(
        const ProfileEditState.failure(
          'Unable to save your profile. Please try again.',
        ),
      );
    }
  }
}
