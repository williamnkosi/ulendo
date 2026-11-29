import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_models/ulendo_models.dart';

class MockTrips extends Mock implements TripManagementRepository {}

void main() {
  const pickup = Location(lat: 0, lng: 0, address: 'Pickup');
  const dropoff = Location(lat: 1, lng: 1, address: 'Dropoff');
  const request = RequestTripEvent(pickup: pickup, dropoff: dropoff);
  const response = RideRequestResult(
    rideId: 'ride-123',
    status: RideStatus.offered,
  );
  late MockTrips repository;

  setUp(() => repository = MockTrips());

  test('starts without an active request', () async {
    final bloc = TripManagementBloc(repository: repository);
    expect(bloc.state, isA<TripInitial>());
    expect(bloc.state.currentRide, isNull);
    await bloc.close();
  });

  blocTest<TripManagementBloc, TripManagementState>(
    'retains the backend ride ID and typed status',
    build: () {
      when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .thenAnswer((_) async => response);
      return TripManagementBloc(repository: repository);
    },
    act: (bloc) => bloc.add(request),
    expect: () => [
      isA<TripRequesting>(),
      isA<TripSearching>()
          .having((s) => s.ride.rideId, 'ride ID in emitted state', 'ride-123')
          .having((s) => s.ride.status, 'typed status', RideStatus.offered),
    ],
    verify: (bloc) {
      expect(bloc.state.currentRide?.rideId, 'ride-123');
      expect(bloc.state.currentRide?.status, RideStatus.offered);
    },
  );

  blocTest<TripManagementBloc, TripManagementState>(
    'request rejection reports an error without retaining a ride',
    build: () {
      when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
          .thenThrow(Exception('Request rejected'));
      return TripManagementBloc(repository: repository);
    },
    act: (bloc) => bloc.add(request),
    expect: () => [isA<TripRequesting>(), isA<TripError>()],
    verify: (bloc) => expect(bloc.state.currentRide, isNull),
  );

  test('repeated taps do not submit another pending request', () async {
    final entered = Completer<void>();
    final pending = Completer<RideRequestResult>();
    when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .thenAnswer((_) {
          entered.complete();
          return pending.future;
        });
    final bloc = TripManagementBloc(repository: repository);
    bloc.add(request);
    await entered.future;
    expect(bloc.state, isA<TripRequesting>());
    expect(bloc.state.currentRide, isNull);
    bloc.add(request);
    await Future<void>.delayed(Duration.zero);
    pending.complete(response);
    await bloc.close();
    verify(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .called(1);
  });

  test('ride identity stays in state when the driver accepts', () async {
    when(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .thenAnswer((_) async => response);
    final bloc = TripManagementBloc(repository: repository);
    final searching = bloc.stream.firstWhere((s) => s is TripSearching);
    bloc.add(request);
    await searching;
    final accepted = bloc.stream.firstWhere((s) => s is TripAccepted);
    bloc.add(const TripAcceptedEvent());
    final state = await accepted;
    expect(state.currentRide?.rideId, 'ride-123');
    expect(state.currentRide?.status, RideStatus.accepted);
    bloc.add(request);
    await bloc.close();
    verify(() => repository.requestTrip(pickup: pickup, dropoff: dropoff))
        .called(1);
  });
}
