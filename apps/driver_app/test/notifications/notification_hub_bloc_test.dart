import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/notifications/bloc/notification_hub_bloc.dart';
import 'package:driver_app/home/widgets/driver_readiness_panel.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/messaging/messaging.dart';

class Registration extends Mock implements DeviceRegistration {}

class Messages extends Mock implements FCMService {}

void main() {
  late Registration registration;
  late Messages messages;
  late StreamController<DeviceRegistrationStatus> statuses;
  late DeviceRegistrationStatus status;
  String? uid;
  setUp(() {
    registration = Registration();
    messages = Messages();
    statuses = StreamController<DeviceRegistrationStatus>.broadcast(sync: true);
    status = DeviceRegistrationStatus.idle;
    uid = 'A';
    when(() => registration.status).thenAnswer((_) => status);
    when(() => registration.statuses).thenAnswer((_) => statuses.stream);
    when(() => messages.dispose()).thenAnswer((_) async {});
  });
  tearDown(() => statuses.close());
  NotificationHubBloc build() => NotificationHubBloc(
    fcmService: messages,
    registration: registration,
    currentUid: () => uid,
  );
  Future<void> flush() =>
      Future<void>.delayed(const Duration(milliseconds: 10));
  test('initial not ready', () async {
    final bloc = build();
    expect(bloc.state, const FCMInitial());
    expect(driverAlertsConnected(bloc.state), isFalse);
    await bloc.close();
    verifyNever(() => registration.dispose());
  });
  blocTest<NotificationHubBloc, NotificationHubState>(
    'late acknowledgement and refresh failure',
    build: build,
    act: (b) async {
      b.add(const InitializeNotificationHubEvent(driverId: 'A'));
      await flush();
      status = DeviceRegistrationStatus.registering;
      statuses.add(status);
      await flush();
      status = DeviceRegistrationStatus.registered;
      statuses.add(status);
      await flush();
      status = DeviceRegistrationStatus.unavailable;
      statuses.add(status);
    },
    expect: () => [
      const FCMInitial(),
      const FCMInitializing(),
      const FCMReady(),
      const FCMError(
        'Notifications unavailable. Enable notifications and retry.',
      ),
    ],
  );
  blocTest<NotificationHubBloc, NotificationHubState>(
    'message cannot establish readiness',
    build: build,
    act: (b) {
      b.add(const InitializeNotificationHubEvent(driverId: 'A'));
      b.add(const NotificationReceivedEvent(message: RemoteMessage()));
    },
    expect: () => <NotificationHubState>[const FCMInitial()],
  );
  blocTest<NotificationHubBloc, NotificationHubState>(
    'account switch rejects stale ready',
    build: build,
    act: (b) async {
      b.add(const InitializeNotificationHubEvent(driverId: 'A'));
      await flush();
      uid = 'B';
      status = DeviceRegistrationStatus.registered;
      statuses.add(status);
    },
    expect: () => <NotificationHubState>[const FCMInitial()],
  );
  blocTest<NotificationHubBloc, NotificationHubState>(
    'retry and shell close never dispose app registration',
    build: build,
    act: (b) async {
      b.add(const InitializeNotificationHubEvent(driverId: 'A'));
      await flush();
      status = DeviceRegistrationStatus.unavailable;
      statuses.add(status);
      await flush();
      b.add(const InitializeNotificationHubEvent(driverId: 'A'));
      await flush();
      status = DeviceRegistrationStatus.registered;
      statuses.add(status);
    },
    expect: () => [
      const FCMInitial(),
      const FCMError(
        'Notifications unavailable. Enable notifications and retry.',
      ),
      const FCMReady(),
    ],
    verify: (_) {
      verify(() => registration.retry()).called(2);
      verifyNever(() => registration.dispose());
    },
  );
}
