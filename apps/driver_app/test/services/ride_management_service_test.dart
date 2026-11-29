import 'package:cloud_functions/cloud_functions.dart';
import 'package:driver_app/services/ride_management_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_models/models/ride_command.dart';
import 'package:ulendo_models/models/driver_availability_command.dart';

class MockFunctions extends Mock implements FirebaseFunctions {}

class MockCallable extends Mock implements HttpsCallable {}

class MockResult extends Mock implements HttpsCallableResult<dynamic> {}

void main() {
  late MockFunctions functions;
  late MockCallable callable;
  late MockResult result;
  late RideManagementService service;

  setUp(() {
    functions = MockFunctions();
    callable = MockCallable();
    result = MockResult();
    service = RideManagementService(functions: functions);
  });

  for (final operation in RideCommand.values) {
    test(
      '${operation.name} sends the ride ID and checks the server result',
      () async {
        when(() => functions.httpsCallable(operation.functionName))
            .thenReturn(callable);
        when(() => callable.call<dynamic>(any()))
            .thenAnswer((_) async => result);
        when(() => result.data).thenReturn({
          'rideId': 'ride-123',
          'status': operation.resultStatus.wireValue,
        });
        final command = switch (operation) {
          RideCommand.accept => service.acceptRide,
          RideCommand.arriveAtPickup => service.arriveAtPickup,
          RideCommand.start => service.startRide,
          RideCommand.complete => service.completeRide,
        };
        await command('ride-123');
        verify(() => callable.call<dynamic>({'rideId': 'ride-123'})).called(1);

        when(() => result.data).thenReturn({
          'rideId': 'different-ride',
          'status': operation.resultStatus.wireValue,
        });
        await expectLater(
          command('ride-123'),
          throwsA(isA<RideManagementException>()),
        );

        when(() => result.data)
            .thenReturn({'rideId': 'ride-123', 'status': 'unknown_status'});
        await expectLater(
          command('ride-123'),
          throwsA(isA<RideManagementException>()),
        );
      },
    );
  }

  test('backend rejection preserves the error code', () async {
    when(() => functions.httpsCallable(RideCommand.accept.functionName))
        .thenReturn(callable);
    when(() => callable.call<dynamic>(any())).thenThrow(
      FirebaseFunctionsException(
        code: 'permission-denied',
        message: 'Assigned driver only.',
      ),
    );
    await expectLater(
      service.acceptRide('ride-123'),
      throwsA(
        isA<RideManagementException>()
            .having((e) => e.code, 'code', 'permission-denied')
            .having((e) => e.message, 'message', 'Assigned driver only.'),
      ),
    );
  });

  test('blank ride ID never calls Firebase', () async {
    await expectLater(
      service.acceptRide(' '),
      throwsA(isA<RideManagementException>()),
    );
    verifyNever(() => functions.httpsCallable(any()));
  });

  for (final operation in DriverAvailabilityCommand.values) {
    test(
      '${operation.name} calls Firebase without a driver-supplied ID',
      () async {
        when(() => functions.httpsCallable(operation.functionName))
            .thenReturn(callable);
        when(() => callable.call<dynamic>()).thenAnswer((_) async => result);
        when(() => result.data).thenReturn({
          'driverId': 'driver-123',
          'status': operation.resultStatus.wireValue,
        });
        final command = operation == DriverAvailabilityCommand.goOnline
            ? service.goOnline
            : service.goOffline;
        await command();
        verify(() => callable.call<dynamic>()).called(1);

        when(() => result.data)
            .thenReturn({'driverId': 'driver-123', 'status': 'unknown'});
        await expectLater(command(), throwsA(isA<RideManagementException>()));

        when(() => callable.call<dynamic>()).thenThrow(
          FirebaseFunctionsException(
            code: 'failed-precondition',
            message: 'Ride active',
          ),
        );
        await expectLater(
          command(),
          throwsA(
            isA<RideManagementException>().having(
              (e) => e.code,
              'code',
              'failed-precondition',
            ),
          ),
        );
      },
    );
  }
}
