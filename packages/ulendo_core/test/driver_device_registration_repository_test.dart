import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/messaging/messaging.dart';

class Functions extends Mock implements FirebaseFunctions {}

class Callable extends Mock implements HttpsCallable {}

class Result extends Mock implements HttpsCallableResult<void> {}

void main() {
  for (final driver in [false, true]) {
    test('exact ${driver ? 'driver' : 'rider'} callable contract', () async {
      final functions = Functions();
      final callable = Callable();
      final register = driver
          ? 'registerDriverDeviceFunction'
          : 'registerRiderDeviceFunction';
      final unregister = driver
          ? 'unregisterDriverDeviceFunction'
          : 'unregisterRiderDeviceFunction';
      when(() => functions.httpsCallable(register)).thenReturn(callable);
      when(() => functions.httpsCallable(unregister)).thenReturn(callable);
      when(() => callable.call<void>(any())).thenAnswer((_) async => Result());
      final api = driver
          ? FirebaseDriverDeviceRegistrationRepository(functions: functions)
          : FirebaseDeviceRegistrationRepository(functions: functions);
      await api.register(
        uid: 'A',
        token: ' exact token ',
        registrationId: 's' * 64,
        platform: 'ios',
        previousToken: 'old',
      );
      verify(
        () => callable.call<void>({
          'accountUid': 'A',
          'token': ' exact token ',
          'registrationId': 's' * 64,
          'platform': 'ios',
          'previousToken': 'old',
        }),
      ).called(1);
      await api.unregister(
        uid: 'A',
        token: ' exact token ',
        registrationId: 's' * 64,
      );
      verify(
        () => callable.call<void>({
          'accountUid': 'A',
          'token': ' exact token ',
          'registrationId': 's' * 64,
        }),
      ).called(1);
      verify(() => functions.httpsCallable(register)).called(1);
      verify(() => functions.httpsCallable(unregister)).called(1);
    });
  }
}
