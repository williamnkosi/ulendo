import 'dart:async';

import 'package:driver_app/rides/bloc/ride_management_bloc.dart';
import 'package:driver_app/rides/data/driver_session_repository.dart';
import 'package:driver_app/services/location_service.dart';
import 'package:driver_app/services/driver_presence_service.dart';
import 'package:driver_app/services/polyline_service.dart';
import 'package:driver_app/services/ride_management_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_models/models/active_trip.dart';
import 'package:ulendo_models/models/driver_status.dart';
import 'package:ulendo_models/models/location.dart';
import 'package:ulendo_models/models/location_data.dart';
import 'package:ulendo_models/models/ride_status.dart';
import 'package:ulendo_models/models/ride_command.dart';

class MockPresence extends Mock implements DriverPresenceService {}

class MockLocation extends Mock implements LocationService {}

class MockPolylines extends Mock implements PolylineService {}

class MockCommands extends Mock implements RideManagementService {}

class MockRepository extends Mock implements DriverSessionRepository {}

ActiveTrip trip(RideStatus status, {String id = 'ride-123'}) => ActiveTrip(
  rideId: id,
  riderId: 'rider-123',
  driverId: 'driver-123',
  status: status,
  pickup: const Location(lat: 1, lng: 2, address: 'Pickup'),
  dropoff: const Location(lat: 3, lng: 4, address: 'Dropoff'),
);

void main() {
  setUpAll(() => registerFallbackValue(Duration.zero));
  late MockLocation location;
  late MockPresence presence;
  late MockPolylines polylines;
  late MockCommands commands;
  late MockRepository repository;
  late StreamController<DriverSession> sessions;
  late RideManagementBloc bloc;
  late List<RideManagementState> observed;
  late bool requirementsMet;

  Future<void> flush() async {
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Object? tripDetails(RideManagementState state) => switch (state) {
    RideOffered(:final notification) => notification,
    EnRouteToPickup(:final rideId, :final rideRequest, :final polylines) => [
      rideId,
      rideRequest,
      polylines,
    ],
    Waiting(:final rideId, :final rideRequest) => (rideId, rideRequest),
    EnRouteToDestination(:final rideId, :final rideRequest, :final polylines) =>
      [rideId, rideRequest, polylines],
    _ => null,
  };

  Future<void> publish(
    ActiveTrip? active, {
    DriverStatus status = DriverStatus.busy,
    String? pendingId,
  }) async {
    sessions.add((
      availability: status,
      rideId: active?.rideId ?? pendingId,
      trip: active,
    ));
    await flush();
  }

  setUp(() async {
    requirementsMet = true;
    location = MockLocation();
    presence = MockPresence();
    when(() => presence.start()).thenAnswer((_) async {});
    when(() => presence.dispose()).thenAnswer((_) async {});
    polylines = MockPolylines();
    commands = MockCommands();
    repository = MockRepository();
    sessions = StreamController<DriverSession>.broadcast();
    when(() => repository.watchSession()).thenAnswer((_) => sessions.stream);
    when(() => repository.getEndedTrip(any())).thenAnswer((_) async => null);
    when(() => repository.getCompletedTrip(any()))
        .thenAnswer((_) async => null);
    when(() => location.isStreaming()).thenReturn(false);
    when(() => location.currentLocation).thenReturn(
      const LocationData(driverId: 'driver-123', latitude: 1, longitude: 2),
    );
    when(
      () => location.startLocationStreaming(
        updateInterval: any(named: 'updateInterval'),
      ),
    ).thenAnswer((_) async {});
    when(() => location.listenToLocationUpdates())
        .thenAnswer((_) => const Stream.empty());
    when(() => location.stopLocationStreaming()).thenAnswer((_) async {});
    when(() => location.dispose()).thenAnswer((_) async {});
    when(
      () => polylines.getPolylines(
        pickupLat: any(named: 'pickupLat'),
        pickupLng: any(named: 'pickupLng'),
        dropoffLat: any(named: 'dropoffLat'),
        dropoffLng: any(named: 'dropoffLng'),
      ),
    ).thenAnswer((_) async => {});
    when(() => commands.goOnline()).thenAnswer((_) async {});
    when(() => commands.goOffline()).thenAnswer((_) async {});
    when(() => commands.declineRide(any())).thenAnswer((_) async {});
    when(() => commands.acceptRide(any())).thenAnswer((_) async {});
    when(() => commands.arriveAtPickup(any())).thenAnswer((_) async {});
    when(() => commands.startRide(any())).thenAnswer((_) async {});
    when(() => commands.completeRide(any())).thenAnswer((_) async {});
    bloc = RideManagementBloc(
      locationService: location,
      polylineService: polylines,
      rideManagementService: commands,
      sessionRepository: repository,
      presenceService: presence,
      canGoOnline: () async => requirementsMet,
    );
    observed = [];
    bloc.stream.listen(observed.add);
    await flush();
  });

  tearDown(() async {
    await bloc.close();
    expect(sessions.hasListener, isFalse);
    await sessions.close();
  });

  for (final outcome in [
    RideStatus.cancelled,
    RideStatus.expired,
    RideStatus.declined,
  ]) {
    test('$outcome remains visible after the assignment clears', () async {
      await publish(trip(outcome), status: DriverStatus.offered);
      await publish(null, status: DriverStatus.available);
      expect(bloc.state, RideEnded(outcome));
      bloc.add(const AcceptRideEvent());
      await flush();
      verifyNever(() => commands.acceptRide(any()));
      bloc.add(const DismissEndedEvent());
      await flush();
      expect(bloc.state, isA<Online>());
    });
  }

  test('released expired offer resumes availability without reading the reassigned ride', () async {
    when(() => repository.getEndedTrip(any()))
        .thenThrow(StateError('Permission denied after reassignment'));
    await publish(trip(RideStatus.offered), status: DriverStatus.offered);
    await publish(null, status: DriverStatus.available);
    expect(bloc.state, isA<Online>());
    expect(bloc.canChangeAvailability, isTrue);
    verifyNever(() => repository.getEndedTrip(any()));
    bloc.add(const AcceptRideEvent());
    await flush();
    verifyNever(() => commands.acceptRide(any()));
    await publish(
      trip(RideStatus.offered, id: 'ride-next'),
      status: DriverStatus.offered,
    );
    expect((bloc.state as RideOffered).notification.rideId, 'ride-next');
  });

  test(
    'decline release resumes availability before a delayed command reply',
    () async {
      final reply = Completer<void>();
      when(() => commands.declineRide(any())).thenAnswer((_) => reply.future);
      when(() => repository.getEndedTrip(any()))
          .thenThrow(StateError('Permission denied after reassignment'));
      await publish(trip(RideStatus.offered), status: DriverStatus.offered);
      bloc.add(const DeclineRideEvent());
      await flush();
      await publish(null, status: DriverStatus.available);
      expect(bloc.state, isA<Online>());
      expect(bloc.canChangeAvailability, isTrue);
      verifyNever(() => repository.getEndedTrip(any()));
      await publish(
        trip(RideStatus.offered, id: 'ride-next'),
        status: DriverStatus.offered,
      );
      reply.complete();
      await flush();
      expect((bloc.state as RideOffered).notification.rideId, 'ride-next');
    },
  );

  test(
    'decline submits once, blocks acceptance, and waits for the backend',
    () async {
      await publish(trip(RideStatus.offered), status: DriverStatus.offered);
      final pending = Completer<void>();
      when(() => commands.declineRide(any())).thenAnswer((_) => pending.future);
      bloc.add(const DeclineRideEvent());
      await flush();
      bloc.add(const DeclineRideEvent());
      bloc.add(const AcceptRideEvent());
      await flush();
      verify(() => commands.declineRide('ride-123')).called(1);
      verifyNever(() => commands.acceptRide(any()));
      pending.complete();
      await flush();
      expect(bloc.state, isA<RideOffered>());
      expect(bloc.state.actionFeedback, isA<TripActionAwaitingConfirmation>());
      await publish(trip(RideStatus.declined));
      expect(bloc.state, const RideEnded(RideStatus.declined));
    },
  );

  test('tracking errors retain trip controls and successful updates clear the warning', () async {
    final updates = StreamController<LocationData>.broadcast();
    when(() => location.listenToLocationUpdates())
        .thenAnswer((_) => updates.stream);
    await publish(trip(RideStatus.arrived));
    updates.addError(LocationServiceException('GPS is off.'));
    await flush();
    expect(bloc.state, isA<Waiting>());
    expect(bloc.trackingWarning.value, 'GPS is off.');
    bloc.add(const PassengerPickedUpEvent());
    await flush();
    verify(() => commands.startRide('ride-123')).called(1);
    updates.add(
      const LocationData(driverId: 'driver-123', latitude: 1, longitude: 2),
    );
    await flush();
    expect(bloc.trackingWarning.value, isNull);
    await updates.close();
  });

  test('initial state waits for backend instead of assuming offline', () {
    expect(bloc.state, isA<Synchronizing>());
    expect(bloc.canChangeAvailability, isFalse);
    verify(() => presence.start()).called(1);
  });

  final actions = [
    (RideStatus.offered, RideCommand.accept, const AcceptRideEvent()),
    (
      RideStatus.accepted,
      RideCommand.arriveAtPickup,
      const ArrivedAtPickupEvent(),
    ),
    (RideStatus.arrived, RideCommand.start, const PassengerPickedUpEvent()),
    (RideStatus.inProgress, RideCommand.complete, const CompleteRideEvent()),
  ];
  for (final (phase, command, event) in actions) {
    test(
      '${command.name} loading and failure preserve trip phase and location updates',
      () async {
        final response = Completer<void>();
        switch (command) {
          case RideCommand.decline:
            when(() => commands.declineRide('ride-123'))
                .thenAnswer((_) => response.future);
          case RideCommand.accept:
            when(() => commands.acceptRide('ride-123'))
                .thenAnswer((_) => response.future);
          case RideCommand.arriveAtPickup:
            when(() => commands.arriveAtPickup('ride-123'))
                .thenAnswer((_) => response.future);
          case RideCommand.start:
            when(() => commands.startRide('ride-123'))
                .thenAnswer((_) => response.future);
          case RideCommand.complete:
            when(() => commands.completeRide('ride-123'))
                .thenAnswer((_) => response.future);
        }
        await publish(trip(phase));
        final originalType = bloc.state.runtimeType;
        final originalTrip = tripDetails(bloc.state);
        bloc.add(event);
        await flush();
        expect(bloc.state.runtimeType, originalType);
        expect(
          bloc.state.actionFeedback,
          TripActionFeedback.submitting(command),
        );
        response.completeError(RideManagementException('Rejected'));
        await flush();
        expect(bloc.state.runtimeType, originalType);
        final failure = bloc.state.actionFeedback;
        expect(tripDetails(bloc.state), originalTrip);
        expect(
          failure,
          isA<TripActionFailure>().having((s) => s.command, 'command', command),
        );
        bloc.add(
          const UpdateLocationEvent(
            LocationData(driverId: 'driver-123', latitude: 1.1, longitude: 2.1),
          ),
        );
        await flush();
        expect(bloc.state.runtimeType, originalType);
        expect(bloc.state.actionFeedback, failure);
        expect(tripDetails(bloc.state), originalTrip);
        expect(observed.whereType<RideManagementError>(), isEmpty);
        bloc.add(const DismissActionFeedbackEvent());
        await flush();
        expect(bloc.state.runtimeType, originalType);
        expect(bloc.state.actionFeedback, const TripActionFeedback.idle());
      },
    );
  }

  test(
    'acknowledgement waits inline until the confirmed phase advances',
    () async {
      await publish(trip(RideStatus.offered));
      bloc.add(const AcceptRideEvent());
      await flush();
      expect(bloc.state, isA<RideOffered>());
      expect(
        bloc.state.actionFeedback,
        const TripActionFeedback.awaitingConfirmation(RideCommand.accept),
      );
      await publish(trip(RideStatus.accepted));
      expect(bloc.state, isA<EnRouteToPickup>());
      expect(bloc.state.actionFeedback, const TripActionFeedback.idle());
    },
  );

  test(
    'same-phase snapshots do not discard a pending action failure',
    () async {
      final response = Completer<void>();
      when(() => commands.acceptRide('ride-123'))
          .thenAnswer((_) => response.future);
      await publish(trip(RideStatus.offered));
      bloc.add(const AcceptRideEvent());
      await flush();
      await publish(trip(RideStatus.offered));
      response.completeError(RideManagementException('Response lost'));
      await flush();
      expect(bloc.state, isA<RideOffered>());
      expect(bloc.state.actionFeedback, isA<TripActionFailure>());
    },
  );

  test(
    'a late failure cannot attach to an advanced or replacement trip',
    () async {
      final response = Completer<void>();
      when(() => commands.acceptRide('ride-123'))
          .thenAnswer((_) => response.future);
      await publish(trip(RideStatus.offered));
      bloc.add(const AcceptRideEvent());
      await flush();
      await publish(trip(RideStatus.accepted));
      response.completeError(RideManagementException('Late response'));
      await flush();
      expect(bloc.state, isA<EnRouteToPickup>());
      expect(bloc.state.actionFeedback, const TripActionFeedback.idle());
      await publish(trip(RideStatus.offered, id: 'replacement'));
      expect((bloc.state as RideOffered).notification.rideId, 'replacement');
      expect(bloc.state.actionFeedback, const TripActionFeedback.idle());
    },
  );

  for (final status in [DriverStatus.offline, DriverStatus.available]) {
    test(
      'restores ${status.name} without calling availability commands',
      () async {
        await publish(null, status: status);
        expect(
          bloc.state,
          status == DriverStatus.offline ? isA<Offline>() : isA<Online>(),
        );
        expect(bloc.isOnline, status != DriverStatus.offline);
        expect(bloc.canChangeAvailability, isTrue);
        verifyNever(() => commands.goOnline());
        verifyNever(() => commands.goOffline());
      },
    );
  }

  final phases = <RideStatus, Matcher>{
    RideStatus.offered: isA<RideOffered>(),
    RideStatus.accepted: isA<EnRouteToPickup>(),
    RideStatus.arrived: isA<Waiting>(),
    RideStatus.inProgress: isA<EnRouteToDestination>(),
    RideStatus.completed: isA<RideCompleted>(),
  };
  for (final entry in phases.entries) {
    test('restores existing ${entry.key.wireValue} trip', () async {
      await publish(trip(entry.key));
      expect(bloc.state, entry.value);
      expect(bloc.canChangeAvailability, isFalse);
      verifyNever(() => commands.acceptRide(any()));
      verifyNever(() => commands.startRide(any()));
    });
  }

  test('follows every live phase using authoritative snapshots', () async {
    for (final entry in phases.entries) {
      await publish(trip(entry.key));
      expect(bloc.state, entry.value);
    }
  });

  test(
    'assignment removal dismisses offer without marking it completed',
    () async {
      await publish(trip(RideStatus.offered));
      await publish(null, status: DriverStatus.available);
      expect(bloc.state, isA<Online>());
      expect(observed.whereType<RideCompleted>(), isEmpty);
      verifyNever(() => repository.getCompletedTrip(any()));
    },
  );

  test('missing assignment details hide stale trip controls', () async {
    await publish(trip(RideStatus.accepted));
    await publish(null, pendingId: 'replacement');
    expect(bloc.state, isA<Synchronizing>());
    expect(bloc.canChangeAvailability, isFalse);
  });

  test('completion requires server history after pointer is cleared', () async {
    when(() => repository.getCompletedTrip('ride-123'))
        .thenAnswer((_) async => trip(RideStatus.completed));
    await publish(trip(RideStatus.inProgress));
    await publish(null, status: DriverStatus.available);
    expect(bloc.state, isA<RideCompleted>());
    expect((bloc.state as RideCompleted).rideId, 'ride-123');
    expect(bloc.canChangeAvailability, isTrue);
  });

  test('missing history never invents successful completion', () async {
    await publish(trip(RideStatus.inProgress));
    await publish(null, status: DriverStatus.available);
    expect(bloc.state, isA<Online>());
    expect(observed.whereType<RideCompleted>(), isEmpty);
  });

  test('history failure exposes retry and successful retry recovers', () async {
    when(() => repository.getCompletedTrip('ride-123'))
        .thenThrow(StateError('Network failed'));
    await publish(trip(RideStatus.inProgress));
    await publish(null, status: DriverStatus.available);
    expect(bloc.state, isA<SyncFailure>());
    when(() => repository.getCompletedTrip('ride-123'))
        .thenAnswer((_) async => trip(RideStatus.completed));
    bloc.add(const RetrySyncEvent());
    await flush();
    await publish(null, status: DriverStatus.available);
    expect(bloc.state, isA<RideCompleted>());
  });

  test('late history cannot replace a newer trip', () async {
    final history = Completer<ActiveTrip?>();
    when(() => repository.getCompletedTrip('ride-123'))
        .thenAnswer((_) => history.future);
    await publish(trip(RideStatus.inProgress));
    await publish(null, status: DriverStatus.available);
    await publish(trip(RideStatus.offered, id: 'ride-new'));
    history.complete(trip(RideStatus.completed));
    await flush();
    expect((bloc.state as RideOffered).notification.rideId, 'ride-new');
  });

  test('late route cannot resurrect a removed trip', () async {
    final route = Completer<Set<Polyline>>();
    when(
      () => polylines.getPolylines(
        pickupLat: any(named: 'pickupLat'),
        pickupLng: any(named: 'pickupLng'),
        dropoffLat: any(named: 'dropoffLat'),
        dropoffLng: any(named: 'dropoffLng'),
      ),
    ).thenAnswer((_) => route.future);
    await publish(trip(RideStatus.accepted));
    await publish(null, status: DriverStatus.available);
    route.complete({});
    await flush();
    expect(bloc.state, isA<Online>());
  });

  test('disconnect retains the trip with disabled actions; reconnect restores progress', () async {
    await publish(trip(RideStatus.accepted));
    sessions.addError(StateError('Disconnected'));
    await flush();
    expect(bloc.state, isA<EnRouteToPickup>());
    expect(bloc.state.actionFeedback, isA<TripActionReconnecting>());
    expect(bloc.state.actionFeedback.isPending, isTrue);
    expect(bloc.canChangeAvailability, isFalse);
    await publish(null, pendingId: 'ride-123');
    expect(bloc.state, isA<EnRouteToPickup>());
    bloc.add(const ArrivedAtPickupEvent());
    await flush();
    verifyNever(() => commands.arriveAtPickup(any()));
    await publish(trip(RideStatus.inProgress));
    expect(bloc.state, isA<EnRouteToDestination>());
  });

  test('commands wait for snapshots and late acknowledgement cannot resurrect offer', () async {
    final response = Completer<void>();
    when(() => commands.acceptRide('ride-123'))
        .thenAnswer((_) => response.future);
    await publish(trip(RideStatus.offered));
    bloc.add(const AcceptRideEvent());
    await flush();
    expect(bloc.state, isA<RideOffered>());
    await publish(null, status: DriverStatus.available);
    response.complete();
    await flush();
    expect(bloc.state, isA<Online>());
  });

  test('duplicate command taps issue one callable while pending', () async {
    final response = Completer<void>();
    when(() => commands.acceptRide('ride-123'))
        .thenAnswer((_) => response.future);
    await publish(trip(RideStatus.offered));
    bloc.add(const AcceptRideEvent());
    bloc.add(const AcceptRideEvent());
    await flush();
    verify(() => commands.acceptRide('ride-123')).called(1);
    response.complete();
  });

  test('late acknowledgement cannot unlock a newer trip action', () async {
    final acceptance = Completer<void>();
    final arrival = Completer<void>();
    when(() => commands.acceptRide('ride-123'))
        .thenAnswer((_) => acceptance.future);
    when(() => commands.arriveAtPickup('ride-123'))
        .thenAnswer((_) => arrival.future);
    await publish(trip(RideStatus.offered));
    bloc.add(const AcceptRideEvent());
    await flush();
    await publish(trip(RideStatus.accepted));
    bloc.add(const ArrivedAtPickupEvent());
    await flush();
    acceptance.complete();
    await flush();
    bloc.add(const ArrivedAtPickupEvent());
    await flush();
    expect(
      bloc.state.actionFeedback,
      const TripActionFeedback.submitting(RideCommand.arriveAtPickup),
    );
    verify(() => commands.arriveAtPickup('ride-123')).called(1);
    arrival.complete();
    await flush();
    bloc.add(const ArrivedAtPickupEvent());
    await flush();
    expect(
      bloc.state.actionFeedback,
      const TripActionFeedback.awaitingConfirmation(RideCommand.arriveAtPickup),
    );
    verifyNever(() => commands.arriveAtPickup('ride-123'));
    await publish(trip(RideStatus.arrived));
    expect(bloc.state.actionFeedback, const TripActionFeedback.idle());
  });

  test(
    'route failure does not prevent restored ride or start command',
    () async {
      when(
        () => polylines.getPolylines(
          pickupLat: any(named: 'pickupLat'),
          pickupLng: any(named: 'pickupLng'),
          dropoffLat: any(named: 'dropoffLat'),
          dropoffLng: any(named: 'dropoffLng'),
        ),
      ).thenThrow(StateError('Routes unavailable'));
      await publish(trip(RideStatus.arrived));
      bloc.add(const PassengerPickedUpEvent());
      await flush();
      verify(() => commands.startRide('ride-123')).called(1);
      await publish(trip(RideStatus.inProgress));
      expect(bloc.state, isA<EnRouteToDestination>());
    },
  );

  test(
    'GPS failure still restores trip without inventing coordinates',
    () async {
      when(() => location.currentLocation).thenReturn(null);
      when(
        () => location.startLocationStreaming(
          updateInterval: any(named: 'updateInterval'),
        ),
      ).thenThrow(StateError('GPS denied'));
      await publish(trip(RideStatus.accepted));
      expect(bloc.state, isA<EnRouteToPickup>());
      expect((bloc.state as EnRouteToPickup).currentLocation, isNull);
    },
  );

  test(
    'go-online publishes location and waits for backend availability',
    () async {
      await publish(null, status: DriverStatus.offline);
      bloc.add(const GoOnlineEvent());
      await flush();
      expect(
        bloc.state,
        isA<AvailabilityChanging>().having(
          (s) => s.goingOnline,
          'going online',
          true,
        ),
      );
      expect(bloc.canChangeAvailability, isFalse);
      verifyInOrder([
        () => location.startLocationStreaming(
          updateInterval: const Duration(seconds: 10),
        ),
        () => commands.goOnline(),
      ]);
      await publish(null, status: DriverStatus.available);
      expect(bloc.state, isA<Online>());
    },
  );

  test(
    'go-online after completion resolves without another snapshot',
    () async {
      when(() => repository.getCompletedTrip(any()))
          .thenAnswer((_) async => trip(RideStatus.completed));
      await publish(trip(RideStatus.inProgress));
      await publish(null, status: DriverStatus.available);
      expect(bloc.state, isA<RideCompleted>());

      final command = Completer<void>();
      when(() => commands.goOnline()).thenAnswer((_) => command.future);
      bloc.add(const GoOnlineEvent());
      await flush();
      expect(bloc.state, isA<AvailabilityChanging>());

      command.complete();
      await flush();
      expect(bloc.state, isA<Online>());
      expect(bloc.canChangeAvailability, isTrue);
      verify(() => commands.goOnline()).called(1);
    },
  );

  test('going offline stays loading after acknowledgement until the snapshot arrives', () async {
    await publish(null, status: DriverStatus.available);
    bloc.add(const GoOfflineEvent());
    await flush();
    expect(
      bloc.state,
      isA<AvailabilityChanging>().having(
        (s) => s.goingOnline,
        'going online',
        false,
      ),
    );
    expect(bloc.isOnline, isTrue);
    expect(bloc.canChangeAvailability, isFalse);
    bloc.add(const GoOfflineEvent());
    await flush();
    verify(() => commands.goOffline()).called(1);
    await publish(null, status: DriverStatus.offline);
    expect(bloc.state, isA<Offline>());
    expect(bloc.canChangeAvailability, isTrue);
  });

  test('readiness guard prevents online commands and tracking until requirements are met', () async {
    requirementsMet = false;
    await publish(null, status: DriverStatus.offline);
    bloc.add(const GoOnlineEvent());
    await flush();
    expect(bloc.state, isA<RideManagementError>());
    verifyNever(() => commands.goOnline());
    verifyNever(
      () => location.startLocationStreaming(
        updateInterval: any(named: 'updateInterval'),
      ),
    );
    requirementsMet = true;
    bloc.add(const GoOnlineEvent());
    await flush();
    verify(() => commands.goOnline()).called(1);
  });

  test(
    'going offline remains possible when readiness requirements are missing',
    () async {
      requirementsMet = false;
      await publish(null, status: DriverStatus.available);
      bloc.add(const GoOfflineEvent());
      await flush();
      verify(() => commands.goOffline()).called(1);
    },
  );

  test('going online shows loading immediately while GPS is pending', () async {
    final gps = Completer<void>();
    when(
      () => location.startLocationStreaming(
        updateInterval: any(named: 'updateInterval'),
      ),
    ).thenAnswer((_) => gps.future);
    await publish(null, status: DriverStatus.offline);
    bloc.add(const GoOnlineEvent());
    await flush();
    expect(bloc.state, isA<AvailabilityChanging>());
    bloc.add(const GoOnlineEvent());
    await flush();
    verifyNever(() => commands.goOnline());
    gps.complete();
    await flush();
    verify(() => commands.goOnline()).called(1);
    expect(bloc.state, isA<AvailabilityChanging>());
    await publish(null, status: DriverStatus.available);
    expect(bloc.state, isA<Online>());
  });

  test(
    'failed availability change exits loading and retains acknowledged status',
    () async {
      when(() => commands.goOffline()).thenThrow(StateError('Request failed'));
      await publish(null, status: DriverStatus.available);
      bloc.add(const GoOfflineEvent());
      await flush();
      expect(observed.whereType<AvailabilityChanging>(), hasLength(1));
      expect(bloc.state, isA<RideManagementError>());
      expect(bloc.isOnline, isTrue);
      expect(bloc.canChangeAvailability, isTrue);
    },
  );

  test('availability cannot change while assigned', () async {
    await publish(trip(RideStatus.accepted));
    bloc.add(const GoOfflineEvent());
    await flush();
    verifyNever(() => commands.goOffline());
    expect(bloc.state, isA<EnRouteToPickup>());
  });

  test('presence must be registered before going online', () async {
    when(() => presence.start()).thenThrow(StateError('Presence unavailable'));
    await publish(null, status: DriverStatus.offline);
    bloc.add(const GoOnlineEvent());
    await flush();
    expect(bloc.state, isA<RideManagementError>());
    verifyNever(() => commands.goOnline());
    verifyNever(
      () => location.startLocationStreaming(
        updateInterval: any(named: 'updateInterval'),
      ),
    );
  });
}
