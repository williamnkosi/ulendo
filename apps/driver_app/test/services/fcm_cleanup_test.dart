import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/messaging/fcm_service.dart';

class MockMessaging extends Mock implements FirebaseMessaging {}

class MockDatabase extends Mock implements FirebaseDatabase {}

class MockReference extends Mock implements DatabaseReference {}

class MockTransactionResult extends Mock implements TransactionResult {}

void main() {
  setUpAll(() {
    registerFallbackValue((Object? value) => Transaction.success(value));
  });
  late MockMessaging messaging;
  late MockReference reference;
  late StreamController<String> refresh;
  late FCMService service;
  late Map<String, Object?> driver;
  Future<void>? blockedWrite;

  Future<void> flush() async {
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  setUp(() {
    messaging = MockMessaging();
    reference = MockReference();
    final database = MockDatabase();
    refresh = StreamController<String>.broadcast();
    driver = {'status': 'available'};
    blockedWrite = null;
    when(() => messaging.getToken()).thenAnswer((_) async => 'token');
    when(() => messaging.deleteToken()).thenAnswer((_) async {});
    when(() => messaging.onTokenRefresh).thenAnswer((_) => refresh.stream);
    when(() => database.ref('drivers/driver')).thenReturn(reference);
    when(() => reference.update(any())).thenAnswer((call) async {
      await blockedWrite;
      driver.addAll(
        Map<String, Object?>.from(call.positionalArguments.single as Map),
      );
    });
    when(() => reference.runTransaction(any(), applyLocally: false))
        .thenAnswer((call) async {
          final callback =
              call.positionalArguments.single as Transaction Function(Object?);
          driver = Map<String, Object?>.from(callback(driver).value as Map);
          final result = MockTransactionResult();
          when(() => result.committed).thenReturn(true);
          return result;
        });
    service = FCMService(messaging: messaging, database: database);
  });
  tearDown(() async {
    await service.dispose();
    await refresh.close();
  });

  test('cleanup drains a token refresh before removing registration', () async {
    await service.initialize('driver');
    final pending = Completer<void>();
    blockedWrite = pending.future;
    refresh.add('refreshed-token');
    await flush();
    final cleanup = service.deleteFCMToken(driverId: 'driver');
    await flush();
    pending.complete();
    await cleanup;
    expect(driver.containsKey('fcmToken'), isFalse);
    expect(driver.containsKey('fcmTokenUpdatedAt'), isFalse);
    expect(driver['status'], 'available');
    expect(refresh.hasListener, isFalse);
    verify(() => messaging.deleteToken()).called(1);
  });

  test('cleanup preserves another device registration', () async {
    await service.initialize('driver');
    driver['fcmToken'] = 'another-device';
    await service.deleteFCMToken(driverId: 'driver');
    expect(driver['fcmToken'], 'another-device');
  });

  test(
    'disposal during initialization prevents late token publication',
    () async {
      final token = Completer<String?>();
      when(() => messaging.getToken()).thenAnswer((_) => token.future);
      final initialize = service.initialize('driver');
      await flush();
      await service.dispose();
      token.complete('late-token');
      await initialize;
      verifyNever(() => reference.update(any()));
      expect(refresh.hasListener, isFalse);
    },
  );

  test('cleanup failures propagate to the sign-out caller', () async {
    await service.initialize('driver');
    when(() => messaging.deleteToken())
        .thenThrow(StateError('Token cleanup failed'));
    await expectLater(
      service.deleteFCMToken(driverId: 'driver'),
      throwsStateError,
    );
    expect(refresh.hasListener, isFalse);
  });
}
