import 'package:cloud_functions/cloud_functions.dart';
import 'package:ulendo_core/user_data/user_data_repository.dart';

/// The server provisions missing profiles and preserves account authority.
class RiderProfileRepository extends UserDataRepository {
  @override
  Future<void> updateUser({
    required String uid,
    String? firstName,
    String? lastName,
    String? phoneNumber,
    String? profileImageUrl,
  }) async {
    await FirebaseFunctions.instance
        .httpsCallable('completeRiderProfileFunction')
        .call<dynamic>({
          'accountUid': uid,
          'fields': {
            'firstName': firstName,
            'lastName': lastName,
            'phoneNumber': phoneNumber,
          },
        });
  }
}
