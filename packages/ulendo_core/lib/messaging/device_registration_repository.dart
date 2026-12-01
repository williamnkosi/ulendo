import 'package:cloud_functions/cloud_functions.dart';

abstract interface class DeviceRegistrationRepository {
  Future<void> register({
    required String uid,
    required String token,
    required String registrationId,
    required String platform,
    String? previousToken,
  });
  Future<void> unregister({
    required String uid,
    required String token,
    required String registrationId,
  });
}

class FirebaseDeviceRegistrationRepository
    implements DeviceRegistrationRepository {
  FirebaseDeviceRegistrationRepository({FirebaseFunctions? functions})
    : _functions = functions ?? FirebaseFunctions.instance;
  final FirebaseFunctions _functions;

  @override
  Future<void> register({
    required String uid,
    required String token,
    required String registrationId,
    required String platform,
    String? previousToken,
  }) async {
    await _functions.httpsCallable('registerRiderDeviceFunction').call<void>({
      'accountUid': uid,
      'token': token,
      'registrationId': registrationId,
      'platform': platform,
      'previousToken': ?previousToken,
    });
  }

  @override
  Future<void> unregister({
    required String uid,
    required String token,
    required String registrationId,
  }) async {
    await _functions.httpsCallable('unregisterRiderDeviceFunction').call<void>({
      'accountUid': uid,
      'token': token,
      'registrationId': registrationId,
    });
  }
}
