import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rider_app/notifications/rider_notification_cubit.dart';
import 'package:ulendo_core/messaging/fcm_service.dart';

RemoteMessage _rideMessage({
  String? rideId = 'ride-123',
  String? status = 'arrived',
  String? type = 'ride_status',
  String? title = 'Driver has arrived',
  String? body = 'Jane Banda is waiting at your pickup location.',
}) => RemoteMessage(
  data: {'type': ?type, 'rideId': ?rideId, 'status': ?status},
  notification: title != null || body != null
      ? RemoteNotification(title: title, body: body)
      : null,
);

void main() {
  late StreamController<RemoteMessage> foreground;
  late StreamController<RemoteMessage> opened;
  late String? activeUid;

  setUp(() {
    foreground = StreamController<RemoteMessage>.broadcast();
    opened = StreamController<RemoteMessage>.broadcast();
    activeUid = 'rider-1';
  });

  tearDown(() async {
    await foreground.close();
    await opened.close();
  });

  RiderNotificationCubit buildCubit({
    Future<RemoteMessage?> Function()? initialMessage,
  }) => RiderNotificationCubit(
    fcmService: FCMService(
      foreground: foreground.stream,
      opened: opened.stream,
      initialMessage: initialMessage ?? () async => null,
    ),
    expectedUid: 'rider-1',
    currentUid: () => activeUid,
  );

  test('starts idle', () async {
    final cubit = buildCubit();
    expect(cubit.state, const RiderNotificationState.idle());
    await cubit.close();
  });

  blocTest<RiderNotificationCubit, RiderNotificationState>(
    'foreground ride notification emits alert, tap routes to trip, consume resets idle',
    build: buildCubit,
    act: (cubit) async {
      await cubit.start();
      foreground.add(_rideMessage());
      await Future<void>.delayed(Duration.zero);
      cubit.tapForegroundAlert();
      cubit.consumeRoute();
    },
    expect: () => [
      const RiderNotificationState.foregroundAlert(
        alert: RiderRideAlert(
          rideId: 'ride-123',
          title: 'Driver has arrived',
          body: 'Jane Banda is waiting at your pickup location.',
          status: 'arrived',
          sequence: 1,
        ),
      ),
      const RiderNotificationState.routeToTrip(
        alert: RiderRideAlert(
          rideId: 'ride-123',
          title: 'Driver has arrived',
          body: 'Jane Banda is waiting at your pickup location.',
          status: 'arrived',
          sequence: 1,
        ),
      ),
      const RiderNotificationState.idle(),
    ],
  );

  blocTest<RiderNotificationCubit, RiderNotificationState>(
    'dismissAlert clears foreground banner back to idle',
    build: buildCubit,
    act: (cubit) async {
      await cubit.start();
      foreground.add(_rideMessage());
      await Future<void>.delayed(Duration.zero);
      cubit.dismissAlert();
    },
    expect: () => [
      const RiderNotificationState.foregroundAlert(
        alert: RiderRideAlert(
          rideId: 'ride-123',
          title: 'Driver has arrived',
          body: 'Jane Banda is waiting at your pickup location.',
          status: 'arrived',
          sequence: 1,
        ),
      ),
      const RiderNotificationState.idle(),
    ],
  );

  blocTest<RiderNotificationCubit, RiderNotificationState>(
    'background notification tap routes directly to trip',
    build: buildCubit,
    act: (cubit) async {
      await cubit.start();
      opened.add(
        _rideMessage(
          rideId: 'ride-99',
          status: 'accepted',
          title: null,
          body: null,
        ),
      );
      await Future<void>.delayed(Duration.zero);
    },
    expect: () => [
      const RiderNotificationState.routeToTrip(
        alert: RiderRideAlert(
          rideId: 'ride-99',
          title: 'Driver on the way',
          body: 'Your driver is heading to your pickup.',
          status: 'accepted',
          sequence: 1,
        ),
      ),
    ],
  );

  blocTest<RiderNotificationCubit, RiderNotificationState>(
    'terminated initial message routes directly to trip on start',
    build: () => buildCubit(
      initialMessage: () async => _rideMessage(
        rideId: 'ride-cold',
        status: 'completed',
        title: 'Ride completed',
        body: 'Thanks for riding with Ulendo.',
      ),
    ),
    act: (cubit) => cubit.start(),
    expect: () => [
      const RiderNotificationState.routeToTrip(
        alert: RiderRideAlert(
          rideId: 'ride-cold',
          title: 'Ride completed',
          body: 'Thanks for riding with Ulendo.',
          status: 'completed',
          sequence: 1,
        ),
      ),
    ],
  );

  blocTest<RiderNotificationCubit, RiderNotificationState>(
    'ignores malformed, foreign-account, and non-ride messages',
    build: buildCubit,
    act: (cubit) async {
      await cubit.start();
      foreground.add(_rideMessage(rideId: '../bad'));
      foreground.add(_rideMessage(rideId: null));
      foreground.add(_rideMessage(type: 'marketing'));
      activeUid = 'other-rider';
      foreground.add(_rideMessage());
      opened.add(_rideMessage());
      await Future<void>.delayed(Duration.zero);
    },
    expect: () => <RiderNotificationState>[],
  );

  blocTest<RiderNotificationCubit, RiderNotificationState>(
    'handles initialMessage error gracefully without crashing',
    build: () => buildCubit(
      initialMessage: () => Future<RemoteMessage?>.error(StateError('no fcm')),
    ),
    act: (cubit) => cubit.start(),
    expect: () => <RiderNotificationState>[],
  );

  test('close disposes FCM subscriptions', () async {
    final cubit = buildCubit();
    await cubit.start();
    expect(foreground.hasListener, isTrue);
    expect(opened.hasListener, isTrue);
    await cubit.close();
    expect(foreground.hasListener, isFalse);
    expect(opened.hasListener, isFalse);
  });
}
