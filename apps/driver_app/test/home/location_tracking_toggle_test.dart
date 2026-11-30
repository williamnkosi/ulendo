import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/home/widgets/location_tracking_toggle.dart';
import 'package:driver_app/home/widgets/driver_readiness_panel.dart';
import 'package:driver_app/rides/bloc/ride_management_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockRides extends MockBloc<RideManagementEvent, RideManagementState>
    implements RideManagementBloc {}

void main() {
  for (final online in [true, false]) {
    testWidgets(
      'missing requirements ${online ? 'allow going offline' : 'block going online'}',
      (tester) async {
        final bloc = MockRides();
        when(() => bloc.isOnline).thenReturn(online);
        when(() => bloc.canChangeAvailability).thenReturn(true);
        whenListen(
          bloc,
          const Stream<RideManagementState>.empty(),
          initialState: online ? const Online() : const Offline(),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BlocProvider<RideManagementBloc>.value(
                value: bloc,
                child: const DriverOnlineReadiness(
                  allowed: false,
                  driverId: 'driver',
                  child: LocationTrackingToggle(),
                ),
              ),
            ),
          ),
        );
        expect(
          tester.widget<InkWell>(find.byType(InkWell)).onTap,
          online ? isNotNull : isNull,
        );
      },
    );
  }
  for (final online in [true, false]) {
    testWidgets(
      'animates ${online ? 'going online' : 'going offline'} and disables taps',
      (tester) async {
        final bloc = MockRides();
        final states = StreamController<RideManagementState>();
        when(() => bloc.isOnline).thenReturn(!online);
        when(() => bloc.canChangeAvailability).thenReturn(true);
        whenListen(
          bloc,
          states.stream,
          initialState: online ? const Offline() : const Online(),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              appBar: AppBar(
                actions: [
                  BlocProvider<RideManagementBloc>.value(
                    value: bloc,
                    child: const DriverOnlineReadiness(
                      allowed: true,
                      driverId: 'driver',
                      child: LocationTrackingToggle(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.tap(find.byType(InkWell));
        if (online) {
          verify(() => bloc.add(const GoOnlineEvent())).called(1);
        } else {
          verify(() => bloc.add(const GoOfflineEvent())).called(1);
        }
        states.add(AvailabilityChanging(goingOnline: online));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.text(online ? 'Going online…' : 'Going offline…'),
          findsOneWidget,
        );
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(tester.widget<InkWell>(find.byType(InkWell)).onTap, isNull);
        when(() => bloc.isOnline).thenReturn(online);
        states.add(online ? const Online() : const Offline());
        await tester.pumpAndSettle();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text(online ? 'Online' : 'Offline'), findsOneWidget);
        expect(tester.widget<InkWell>(find.byType(InkWell)).onTap, isNotNull);
        await tester.pumpWidget(const SizedBox());
        await states.close();
      },
    );
  }
}
