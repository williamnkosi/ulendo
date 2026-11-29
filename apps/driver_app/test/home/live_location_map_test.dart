import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/home/widgets/live_location_map.dart';
import 'package:driver_app/rides/bloc/ride_management_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class MockRideBloc extends MockBloc<RideManagementEvent, RideManagementState>
    implements RideManagementBloc {}

void main() {
  testWidgets('online failure replaces the location spinner with the error', (
    tester,
  ) async {
    final bloc = MockRideBloc();
    final states = StreamController<RideManagementState>();
    addTearDown(states.close);
    whenListen(bloc, states.stream, initialState: const Offline());

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<RideManagementBloc>.value(
          value: bloc,
          child: const LiveLocationMap(),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    states.add(const RideManagementError('Location upload was denied'));
    await tester.pump();

    expect(find.text('Location upload was denied'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('Current position: null'), findsNothing);
  });
}
