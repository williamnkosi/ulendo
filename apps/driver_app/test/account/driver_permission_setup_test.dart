import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/account/driver_permission_setup.dart';
import 'package:driver_app/home/widgets/driver_readiness_panel.dart';
import 'package:driver_app/notifications/bloc/notification_hub_bloc.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/ulendo_core.dart';

class MockPermissions extends MockBloc<PermissionsEvent, PermissionsState>
    implements PermissionsBloc {}

void main() {
  setUpAll(() => registerFallbackValue(const CheckDriverPermissionsEvent()));
  const denied = PermissionsSuccess(
    grantedPermissions: [],
    deniedPermissions: [
      RideSharingPermission.fineLocation,
      RideSharingPermission.backgroundLocation,
      RideSharingPermission.notifications,
    ],
  );

  test(
    'all permissions and a notification token are required for readiness',
    () {
      expect(driverAccessGranted(denied), isFalse);
      expect(driverAccessGranted(const PermissionsDriverGranted()), isTrue);
      expect(driverAlertsConnected(const FCMReady()), isFalse);
      expect(driverAlertsConnected(const FCMReady(fcmToken: 'token')), isTrue);
      expect(
        driverAlertsConnected(
          const NotificationReceivedState(message: RemoteMessage()),
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'explains access before requesting and permits continuing without access',
    (tester) async {
      final bloc = MockPermissions();
      whenListen(
        bloc,
        const Stream<PermissionsState>.empty(),
        initialState: denied,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<PermissionsBloc>.value(
            value: bloc,
            child: const DriverPermissionSetup(child: Text('Home content')),
          ),
        ),
      );
      expect(find.text('Precise location'), findsOneWidget);
      expect(find.text('Background location'), findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Home content'), findsNothing);
      verifyNever(() => bloc.add(any()));
      final enable = find.text('Enable permissions');
      await tester.ensureVisible(enable);
      await tester.tap(enable);
      verify(() => bloc.add(const RequestDriverPermissionsEvent())).called(1);
      final home = find.text('Continue to Home');
      await tester.ensureVisible(home);
      await tester.tap(home);
      await tester.pumpAndSettle();
      expect(find.text('Home content'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'already granted permissions skip setup; revocation does not hide Home',
    (tester) async {
      final bloc = MockPermissions();
      final states = StreamController<PermissionsState>();
      whenListen(
        bloc,
        states.stream,
        initialState: const PermissionsDriverGranted(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<PermissionsBloc>.value(
            value: bloc,
            child: const DriverPermissionSetup(child: Text('Home content')),
          ),
        ),
      );
      expect(find.text('Home content'), findsOneWidget);
      states.add(denied);
      await tester.pump();
      expect(find.text('Home content'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await states.close();
    },
  );

  testWidgets(
    'an assigned ride bypasses permission setup without requesting access',
    (tester) async {
      final bloc = MockPermissions();
      whenListen(
        bloc,
        const Stream<PermissionsState>.empty(),
        initialState: denied,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<PermissionsBloc>.value(
            value: bloc,
            child: const DriverPermissionSetup(
              recoveringRide: true,
              child: Text('Assigned ride'),
            ),
          ),
        ),
      );
      expect(find.text('Assigned ride'), findsOneWidget);
      verifyNever(() => bloc.add(any()));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
