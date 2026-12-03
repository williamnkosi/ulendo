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
  FirebaseDeviceRegistrationRepository({
    FirebaseFunctions? functions,
    this.registerEndpoint = 'registerRiderDeviceFunction',
    this.unregisterEndpoint = 'unregisterRiderDeviceFunction',
  }) : _functions = functions ?? FirebaseFunctions.instance;
  final FirebaseFunctions _functions;
  final String registerEndpoint;
  final String unregisterEndpoint;

  @override
  Future<void> register({
    required String uid,
    required String token,
    required String registrationId,
    required String platform,
    String? previousToken,
  }) async {
    await _functions.httpsCallable(registerEndpoint).call<void>({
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
    await _functions.httpsCallable(unregisterEndpoint).call<void>({
      'accountUid': uid,
      'token': token,
      'registrationId': registrationId,
    });
  }
}

class FirebaseDriverDeviceRegistrationRepository
    extends FirebaseDeviceRegistrationRepository {
  FirebaseDriverDeviceRegistrationRepository({super.functions})
    : super(
        registerEndpoint: 'registerDriverDeviceFunction',
        unregisterEndpoint: 'unregisterDriverDeviceFunction',
      );
}
