import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_models/ulendo_models.dart';

part 'user_data_event.freezed.dart';

@freezed
sealed class UserDataEvent with _$UserDataEvent {
  const factory UserDataEvent.loaded(String uid) = UserDataLoaded;
  const factory UserDataEvent.changed(UserModel? user, {int? generation}) =
      UserDataChanged;
  const factory UserDataEvent.loadFailed(int generation) = UserDataLoadFailed;
  const factory UserDataEvent.updated({
    required String uid,
    String? firstName,
    String? lastName,
    String? phoneNumber,
    String? profileImageUrl,
  }) = UserDataUpdated;
  const factory UserDataEvent.cleared() = UserDataCleared;
}
