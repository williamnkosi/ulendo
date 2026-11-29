import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_places_autocomplete_text_field/google_places_autocomplete_text_field.dart'
    as places;
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    as maps;
import 'package:rider_app/home/trip_status_view.dart';
import 'package:rider_app/home/trip_map.dart';
import 'package:rider_app/home/ride_request.dart';
import 'package:rider_app/home/ride_locations_cubit.dart';
import 'package:rider_app/trip_management_bloc/trip_management_bloc.dart';
import 'package:rider_app/trip_management_bloc/trip_management_event.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:rider_app/trip_management_bloc/trip_management_state.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_models/ulendo_models.dart';

class FakeMaps extends maps.GoogleMapsFlutterPlatform {
  @override
  Widget buildViewWithConfiguration(
    int creationId,
    PlatformViewCreatedCallback onPlatformViewCreated, {
    required maps.MapWidgetConfiguration widgetConfiguration,
    maps.MapConfiguration mapConfiguration = const maps.MapConfiguration(),
    maps.MapObjects mapObjects = const maps.MapObjects(),
  }) => const SizedBox();
}

class MockTrips extends Mock implements TripManagementRepository {}

void main() {
  setUp(() {
    final previous = maps.GoogleMapsFlutterPlatform.instance;
    maps.GoogleMapsFlutterPlatform.instance = FakeMaps();
    addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
  });
  ActiveTrip trip(RideStatus status) => ActiveTrip(
    rideId: 'ride-123',
    riderId: 'rider',
    driverId: 'driver',
    status: status,
    pickup: const Location(lat: 0, lng: 0, address: 'Pickup address'),
    dropoff: const Location(lat: 1, lng: 1, address: 'Destination address'),
  );

  testWidgets(
    'backend phase changes update progress and preserve route details',
    (tester) async {
      final titles = {
        RideStatus.requested: 'Finding a driver',
        RideStatus.offered: 'Finding a driver',
        RideStatus.accepted: 'Driver on the way',
        RideStatus.arrived: 'Driver has arrived',
        RideStatus.inProgress: 'Ride in progress',
        RideStatus.completed: 'Ride completed',
      };
      for (final entry in titles.entries) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TripStatusView(
                state: TripManagementState.fromTrip(trip(entry.key)),
              ),
            ),
          ),
        );
        expect(find.text(entry.value), findsOneWidget);
        expect(find.text('Pickup address'), findsOneWidget);
        expect(find.text('Destination address'), findsOneWidget);
        expect(find.text('Request a Ride'), findsNothing);
        final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
        expect(
          map.markers.map((m) => m.markerId.value),
          containsAll(['pickup', 'destination']),
        );
        expect(map.markers.any((m) => m.markerId.value == 'driver'), isFalse);
      }
    },
  );

  for (final status in [
    RideStatus.accepted,
    RideStatus.arrived,
    RideStatus.inProgress,
  ]) {
    testWidgets('$status identifies the arriving driver and vehicle', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TripStatusView(
              state: TripManagementState.fromTrip(
                trip(status).copyWith(
                  driverDetails: const DriverDetails(
                    driverId: 'driver',
                    name: 'Jane Banda',
                    vehicleMake: 'Toyota',
                    vehicleModel: 'Corolla',
                    vehicleColor: 'Silver',
                    plate: 'ABC 123',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Jane Banda'), findsOneWidget);
      expect(find.text('Silver Toyota Corolla'), findsOneWidget);
      expect(find.text('Plate: ABC 123'), findsOneWidget);
    });
  }

  testWidgets('legacy trips explain unavailable identification', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TripStatusView(
            state: TripManagementState.fromTrip(trip(RideStatus.accepted)),
          ),
        ),
      ),
    );
    expect(
      find.text('Driver and vehicle details unavailable.'),
      findsOneWidget,
    );
  });

  for (final status in [
    RideStatus.cancelled,
    RideStatus.expired,
    RideStatus.declined,
  ]) {
    testWidgets('$status shows the reason and permits returning home', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TripStatusView(
              state: TripManagementState.fromTrip(trip(status)),
            ),
          ),
        ),
      );
      expect(
        find.text(switch (status) {
          RideStatus.cancelled => 'Ride cancelled',
          RideStatus.declined => 'Driver declined',
          _ => 'Offer expired',
        }),
        findsOneWidget,
      );
      expect(find.text('Back to Home'), findsOneWidget);
      expect(find.byType(GoogleMap), findsNothing);
      expect(find.text('Cancel ride'), findsNothing);
    });
  }

  testWidgets('unmatched expiry explains no availability and offers home', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TripStatusView(
            state: TripManagementState.fromTrip(
              trip(RideStatus.expired).copyWith(driverId: null),
            ),
          ),
        ),
      ),
    );
    expect(find.text('No driver available'), findsOneWidget);
    expect(find.text('Back to Home'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(GoogleMap), findsNothing);
  });

  testWidgets('stalled outcome lookup times out and ignores a late result', (
    tester,
  ) async {
    final repository = MockTrips();
    final pointers = StreamController<String?>();
    final snapshots = StreamController<ActiveTrip?>();
    final history = Completer<ActiveTrip>();
    when(() => repository.watchActiveRideId())
        .thenAnswer((_) => pointers.stream);
    when(() => repository.watchTrip(rideId: 'ride-123'))
        .thenAnswer((_) => snapshots.stream);
    when(() => repository.getEndedTrip(rideId: 'ride-123'))
        .thenThrow(StateError('No terminal live record'));
    when(() => repository.getCompletedTrip(rideId: 'ride-123'))
        .thenAnswer((_) => history.future);
    final bloc = TripManagementBloc(repository: repository);
    addTearDown(() async {
      await bloc.close();
      await pointers.close();
      await snapshots.close();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: bloc,
          child: BlocBuilder<TripManagementBloc, TripManagementState>(
            builder: (_, state) => Scaffold(body: TripStatusView(state: state)),
          ),
        ),
      ),
    );
    pointers.add('ride-123');
    await tester.pump();
    snapshots.add(trip(RideStatus.inProgress));
    await tester.pump();
    pointers.add(null);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('Retry ride outcome'), findsOneWidget);
    expect(bloc.state.activeRideId, 'ride-123');
    history.complete(trip(RideStatus.completed));
    await tester.pump();
    expect(bloc.state, isA<TripError>());
    expect(find.text('Back to Home'), findsNothing);
  });

  testWidgets('loading does not display invented ride details', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TripStatusView(state: TripLoading(rideId: 'ride-123')),
        ),
      ),
    );
    expect(find.text('Loading your ride'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Pickup'), findsNothing);
    expect(find.text('Ride completed'), findsNothing);
  });

  testWidgets('driver marker follows the latest shared ride sample', (
    tester,
  ) async {
    for (final latitude in [10.0, 11.0]) {
      final snapshot = trip(RideStatus.accepted).copyWith(
        driverLocation: DriverLocation(
          latitude: latitude,
          longitude: 20,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TripStatusView(state: TripManagementState.fromTrip(snapshot)),
          ),
        ),
      );
      final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
      final driver = map.markers.singleWhere(
        (m) => m.markerId.value == 'driver',
      );
      expect(driver.position, LatLng(latitude, 20));
      expect(find.text('Waiting for your driver’s location…'), findsNothing);
    }
    await tester.pumpWidget(const SizedBox());
  });

  for (final status in [
    RideStatus.accepted,
    RideStatus.arrived,
    RideStatus.inProgress,
  ]) {
    testWidgets('$status retains progress while hiding stale location', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TripStatusView(
              state: TripManagementState.fromTrip(
                trip(status).copyWith(
                  driverLocation: const DriverLocation(
                    latitude: 10,
                    longitude: 20,
                    updatedAt: 0,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
      expect(
        map.markers.map((m) => m.markerId.value),
        containsAll(['pickup', 'destination']),
      );
      expect(map.markers.any((m) => m.markerId.value == 'driver'), isFalse);
      expect(
        find.textContaining('Location temporarily unavailable'),
        findsOneWidget,
      );
      expect(
        find.text(switch (status) {
          RideStatus.accepted => 'Driver on the way',
          RideStatus.arrived => 'Driver has arrived',
          _ => 'Ride in progress',
        }),
        findsOneWidget,
      );
    });
  }

  testWidgets(
    'driver marker expires without a snapshot and returns on a fresh update',
    (tester) async {
      var now = DateTime.fromMillisecondsSinceEpoch(1000000);
      var sample = DriverLocation(
        latitude: 10,
        longitude: 20,
        updatedAt: now.millisecondsSinceEpoch,
      );
      Future<void> render() => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 280,
              child: TripMap(
                trip: trip(RideStatus.accepted)
                    .copyWith(driverLocation: sample),
                clock: () => now,
              ),
            ),
          ),
        ),
      );
      bool hasDriver() => tester
          .widget<GoogleMap>(find.byType(GoogleMap))
          .markers
          .any((marker) => marker.markerId.value == 'driver');
      await render();
      expect(hasDriver(), isTrue);
      now = now.add(const Duration(seconds: 45));
      await tester.pump(const Duration(seconds: 45));
      expect(hasDriver(), isTrue);
      now = now.add(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(hasDriver(), isFalse);
      expect(
        find.textContaining('Location temporarily unavailable'),
        findsOneWidget,
      );
      sample = DriverLocation(
        latitude: 11,
        longitude: 21,
        updatedAt: now.millisecondsSinceEpoch,
      );
      await render();
      expect(hasDriver(), isTrue);
      expect(
        find.textContaining('Location temporarily unavailable'),
        findsNothing,
      );
      final driver = tester
          .widget<GoogleMap>(find.byType(GoogleMap))
          .markers
          .singleWhere((marker) => marker.markerId.value == 'driver');
      expect(driver.position, const LatLng(11, 21));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('resuming the app rechecks location age immediately', (
    tester,
  ) async {
    var now = DateTime.fromMillisecondsSinceEpoch(1000000);
    final sample = DriverLocation(
      latitude: 10,
      longitude: 20,
      updatedAt: now.millisecondsSinceEpoch,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 280,
            child: TripMap(
              trip: trip(RideStatus.inProgress)
                  .copyWith(driverLocation: sample),
              clock: () => now,
            ),
          ),
        ),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = now.add(const Duration(minutes: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      find.textContaining('Location temporarily unavailable'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<GoogleMap>(find.byType(GoogleMap))
          .markers
          .any((marker) => marker.markerId.value == 'driver'),
      isFalse,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('future timestamps do not appear as a current driver location', (
    tester,
  ) async {
    final now = DateTime.fromMillisecondsSinceEpoch(1000000);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 280,
            child: TripMap(
              trip: trip(RideStatus.arrived).copyWith(
                driverLocation: DriverLocation(
                  latitude: 10,
                  longitude: 20,
                  updatedAt: now
                      .add(const Duration(minutes: 1))
                      .millisecondsSinceEpoch,
                ),
              ),
              clock: () => now,
            ),
          ),
        ),
      ),
    );
    expect(
      find.textContaining('Location temporarily unavailable'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<GoogleMap>(find.byType(GoogleMap))
          .markers
          .any((marker) => marker.markerId.value == 'driver'),
      isFalse,
    );
  });

  testWidgets(
    'failed requests retain locations and a persistent retry action',
    (tester) async {
      dotenv.loadFromString(envString: 'GOOGLE_PLACES_API_KEY=test');
      final repository = MockTrips();
      final pointers = StreamController<String?>();
      final snapshots = StreamController<ActiveTrip?>();
      final firstRequest = Completer<RideRequestResult>();
      final retry = Completer<RideRequestResult>();
      const pickup = Location(lat: 0, lng: 0, address: 'Pickup address');
      const dropoff = Location(lat: 1, lng: 1, address: 'Destination address');
      when(() => repository.watchActiveRideId())
          .thenAnswer((_) => pointers.stream);
      when(() => repository.watchTrip(rideId: 'ride-123'))
          .thenAnswer((_) => snapshots.stream);
      when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .thenAnswer((_) => firstRequest.future);
      final bloc = TripManagementBloc(repository: repository);
      addTearDown(() async {
        await bloc.close();
        await pointers.close();
        await snapshots.close();
        dotenv.clean();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(value: bloc, child: const RideRequestPage()),
        ),
      );
      final fields = find.byType(places.GooglePlacesAutoCompleteTextFormField);
      final pickupField = tester
          .widget<places.GooglePlacesAutoCompleteTextFormField>(fields.at(0));
      final dropoffField = tester
          .widget<places.GooglePlacesAutoCompleteTextFormField>(fields.at(1));
      final pickupPrediction = places.Prediction(
        description: pickup.address,
        lat: '0',
        lng: '0',
      );
      final dropoffPrediction = places.Prediction(
        description: dropoff.address,
        lat: '1',
        lng: '1',
      );
      pickupField.onSuggestionClicked!(pickupPrediction);
      pickupField.onPredictionWithCoordinatesReceived!(pickupPrediction);
      dropoffField.onSuggestionClicked!(dropoffPrediction);
      dropoffField.onPredictionWithCoordinatesReceived!(dropoffPrediction);
      await tester.pump();
      final locations = tester.element(fields.first).read<RideLocationsCubit>();
      await tester.tap(find.text('Search Rides'));
      await tester.pump();
      expect(find.text('Requesting your ride'), findsOneWidget);
      expect(find.text('Search Rides'), findsNothing);
      firstRequest.completeError(StateError('Offline'));
      await tester.pumpAndSettle();
      expect(find.text('Retry request'), findsOneWidget);
      expect(find.textContaining('Your locations are saved'), findsOneWidget);
      expect(
        tester.element(fields.first).read<RideLocationsCubit>(),
        same(locations),
      );
      expect(pickupField.textEditingController!.text, pickup.address);
      expect(dropoffField.textEditingController!.text, dropoff.address);
      expect(locations.request?.pickup, pickup);
      expect(locations.request?.dropoff, dropoff);
      await tester.pump(const Duration(seconds: 8));
      expect(find.textContaining('Your locations are saved'), findsOneWidget);
      when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .thenAnswer((_) => retry.future);
      await tester.tap(find.text('Retry request'));
      await tester.pump();
      expect(find.text('Retry request'), findsNothing);
      verify(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .called(2);
      // An assignment can arrive before the command response.
      pointers.add('ride-123');
      await tester.pump();
      snapshots.add(trip(RideStatus.offered));
      await tester.pump();
      retry.completeError(StateError('Response lost'));
      await tester.pump();
      expect(find.text('Finding a driver'), findsOneWidget);
      expect(find.textContaining('Your locations are saved'), findsNothing);
      expect(bloc.state, isA<TripOffered>());
    },
  );

  testWidgets(
    'acknowledgement timeout retries tracking without another request',
    (tester) async {
      dotenv.loadFromString(envString: 'GOOGLE_PLACES_API_KEY=test');
      final repository = MockTrips();
      final pointers = StreamController<String?>();
      final initialSnapshots = StreamController<ActiveTrip?>();
      final retriedSnapshots = StreamController<ActiveTrip?>();
      when(() => repository.watchActiveRideId())
          .thenAnswer((_) => pointers.stream);
      when(() => repository.watchTrip(rideId: 'ride-123'))
          .thenAnswer((_) => initialSnapshots.stream);
      final requested = trip(RideStatus.requested);
      when(
        () => repository.requestTrip(
          pickup: requested.pickup,
          dropoff: requested.dropoff,
        ),
      ).thenAnswer(
        (_) async => const RideRequestResult(
          rideId: 'ride-123',
          status: RideStatus.offered,
        ),
      );
      final bloc = TripManagementBloc(repository: repository);
      addTearDown(() async {
        await bloc.close();
        await pointers.close();
        await initialSnapshots.close();
        await retriedSnapshots.close();
        dotenv.clean();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(value: bloc, child: const RideRequestPage()),
        ),
      );
      bloc.add(
        RequestTripEvent(pickup: requested.pickup, dropoff: requested.dropoff),
      );
      await tester.pump();
      expect(find.text('Loading your ride'), findsOneWidget);
      expect(bloc.state.activeTrip, isNull);
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.text('Retry ride update'), findsOneWidget);
      expect(find.text('Search Rides'), findsNothing);
      // Even a direct repeated request event cannot create another ride.
      bloc.add(
        RequestTripEvent(pickup: requested.pickup, dropoff: requested.dropoff),
      );
      await tester.pump();
      when(() => repository.watchTrip(rideId: 'ride-123'))
          .thenAnswer((_) => retriedSnapshots.stream);
      await tester.tap(find.text('Retry ride update'));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
      });
      retriedSnapshots.add(trip(RideStatus.accepted));
      await tester.pumpAndSettle();
      expect(find.text('Driver on the way'), findsOneWidget);
      verify(
        () => repository.requestTrip(
          pickup: requested.pickup,
          dropoff: requested.dropoff,
        ),
      ).called(1);
      verify(() => repository.watchTrip(rideId: 'ride-123')).called(2);
    },
  );

  testWidgets(
    'request screen recovers failed completion lookup through retry and home',
    (tester) async {
      dotenv.loadFromString(envString: 'GOOGLE_PLACES_API_KEY=test');
      final repository = MockTrips();
      final pointers = StreamController<String?>();
      final snapshots = StreamController<ActiveTrip?>();
      when(() => repository.watchActiveRideId())
          .thenAnswer((_) => pointers.stream);
      when(() => repository.watchTrip(rideId: 'ride-123'))
          .thenAnswer((_) => snapshots.stream);
      when(() => repository.getCompletedTrip(rideId: 'ride-123'))
          .thenThrow(StateError('History unavailable'));
      when(
        () => repository.requestTrip(
          pickup: trip(RideStatus.requested).pickup,
          dropoff: trip(RideStatus.requested).dropoff,
        ),
      ).thenAnswer(
        (_) async => const RideRequestResult(
          rideId: 'ride-123',
          status: RideStatus.requested,
        ),
      );
      final bloc = TripManagementBloc(repository: repository);
      addTearDown(() async {
        await tester.runAsync(() async {
          await bloc.close();
          await pointers.close();
          await snapshots.close();
        });
        dotenv.clean();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(value: bloc, child: const RideRequestPage()),
        ),
      );
      expect(find.text('Search Rides'), findsOneWidget);

      bloc.add(
        RequestTripEvent(
          pickup: trip(RideStatus.requested).pickup,
          dropoff: trip(RideStatus.requested).dropoff,
        ),
      );
      await tester.pump();
      expect(find.text('Loading your ride'), findsOneWidget);
      pointers.add('ride-123');
      await tester.pump();
      expect(find.text('Loading your ride'), findsOneWidget);
      final phases = {
        RideStatus.offered: 'Finding a driver',
        RideStatus.accepted: 'Driver on the way',
        RideStatus.arrived: 'Driver has arrived',
        RideStatus.inProgress: 'Ride in progress',
      };
      for (final phase in phases.entries) {
        snapshots.add(trip(phase.key));
        await tester.pump();
        await tester.pump();
        expect(find.text(phase.value), findsOneWidget);
        expect(find.text('Search Rides'), findsNothing);
      }

      // The backend removes live data after saving history, without emitting
      // a completed live snapshot. Exercise both removal notifications.
      snapshots.add(null);
      pointers.add(null);
      await tester.pump();
      // Stream cancellation can complete outside Flutter's fake clock.
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      expect(bloc.state, isA<TripError>());
      expect(find.text('Retry ride outcome'), findsOneWidget);
      expect(find.text('Back to Home'), findsNothing);
      expect(find.text('Search Rides'), findsNothing);
      when(() => repository.getCompletedTrip(rideId: 'ride-123'))
          .thenAnswer((_) async => trip(RideStatus.completed));
      await tester.tap(find.text('Retry ride outcome'));
      await tester.pumpAndSettle();
      expect(bloc.state, isA<TripCompleted>());
      await tester.pump();
      expect(find.text('Ride completed'), findsOneWidget);
      await tester.ensureVisible(find.text('Back to Home'));
      await tester.tap(find.text('Back to Home'));
      await tester.pumpAndSettle();
      expect(bloc.state, isA<TripInitial>());
      expect(find.text('Search Rides'), findsOneWidget);
      verify(() => repository.getCompletedTrip(rideId: 'ride-123')).called(2);
    },
  );
}
