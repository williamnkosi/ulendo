import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

class DriverRegistration {
  const DriverRegistration({
    required this.fields,
    required this.step,
    required this.enrolled,
    required this.hasActiveRide,
  });
  final Map<String, String> fields;
  final int step;
  final bool enrolled;
  final bool hasActiveRide;
}

class DriverRegistrationRepository {
  DriverRegistrationRepository({FirebaseFunctions? functions, String? uid})
    : _functions = functions ?? FirebaseFunctions.instance,
      _uid = uid ?? FirebaseAuth.instance.currentUser!.uid;
  final FirebaseFunctions _functions;
  final String _uid;

  Future<DriverRegistration> load() async {
    final result = await _functions
        .httpsCallable('getDriverEnrollmentFunction')
        .call<dynamic>({'accountUid': _uid});
    final data = Map<String, dynamic>.from(result.data as Map);
    return DriverRegistration(
      fields: Map<String, String>.from(data['fields'] as Map),
      step: ((data['step'] as num?)?.toInt() ?? 0).clamp(0, 2),
      enrolled: data['enrolled'] == true,
      hasActiveRide: data['hasActiveRide'] == true,
    );
  }

  Future<void> saveDraft(Map<String, String> fields, int step) async {
    await _functions
        .httpsCallable('saveDriverEnrollmentDraftFunction')
        .call<void>({'accountUid': _uid, 'fields': fields, 'step': step});
  }

  Future<void> submit(Map<String, String> fields) async {
    final response = await _functions
        .httpsCallable('registerDriverFunction')
        .call<dynamic>({'accountUid': _uid, 'fields': fields});
    if ((response.data as Map)['enrolled'] != true) {
      throw StateError('Enrollment not confirmed');
    }
  }
}
