import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_places_autocomplete_text_field/google_places_autocomplete_text_field.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/home/ride_location_repository.dart';
import 'package:rider_app/home/ride_request.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:ulendo_models/ulendo_models.dart' as models;

class _MockTripBloc extends MockBloc<TripManagementEvent, TripManagementState>
    implements TripManagementBloc {}

class _MockLocationRepository extends Mock implements RideLocationRepository {}

void main() {
  setUpAll(() {
    registerFallbackValue(
      const RequestTripEvent(
        pickup: models.Location(lat: 0, lng: 0, address: 'Pickup'),
        dropoff: models.Location(lat: 0, lng: 0, address: 'Dropoff'),
      ),
    );
    registerFallbackValue(Prediction(description: 'fallback'));
  });

  for (final fieldIndex in [0, 1]) {
    testWidgets(
      'field $fieldIndex edits require reselection and send only new location',
      (tester) async {
        dotenv.loadFromString(envString: 'GOOGLE_PLACES_API_KEY=test');
        final bloc = _MockTripBloc();
        when(() => bloc.state).thenReturn(const TripInitial());
        addTearDown(bloc.close);
        await tester.pumpWidget(
          MaterialApp(
            home: BlocProvider<TripManagementBloc>.value(
              value: bloc,
              child: const RideRequestPage(),
            ),
          ),
        );
        final fields = tester
            .widgetList<GooglePlacesAutoCompleteTextFormField>(
              find.byType(GooglePlacesAutoCompleteTextFormField),
            )
            .toList();
        final predictions = [
          Prediction(
            description: 'Pickup',
            placeId: 'pickup',
            lat: '-15',
            lng: '28',
          ),
          Prediction(
            description: 'Dropoff',
            placeId: 'dropoff',
            lat: '-16',
            lng: '29',
          ),
        ];
        for (var index = 0; index < 2; index++) {
          fields[index].onSuggestionClicked!(predictions[index]);
          fields[index].onPredictionWithCoordinatesReceived!(
            predictions[index],
          );
        }
        await tester.pump();
        ElevatedButton button() => tester.widget(find.byType(ElevatedButton));
        final staleButtonCallback = button().onPressed!;

        fields[fieldIndex].textEditingController!.text = 'Edited address';
        // Simulate tapping the still-rendered button before Flutter rebuilds.
        staleButtonCallback();
        verifyNever(() => bloc.add(any()));
        await tester.pump();
        expect(button().onPressed, isNull);

        fields[fieldIndex].textEditingController!.text =
            predictions[fieldIndex].description!;
        fields[fieldIndex].onPredictionWithCoordinatesReceived!(
          predictions[fieldIndex],
        );
        await tester.pump();
        expect(button().onPressed, isNull);
        verifyNever(() => bloc.add(any()));

        final replacement = Prediction(
          description: 'New selected address',
          placeId: 'new',
          lat: '-17',
          lng: '30',
        );
        fields[fieldIndex].onSuggestionClicked!(replacement);
        await tester.pump();
        expect(button().onPressed, isNull);
        fields[fieldIndex].onPredictionWithCoordinatesReceived!(replacement);
        await tester.pump();
        expect(button().onPressed, isNotNull);
        button().onPressed!();
        final event =
            verify(() => bloc.add(captureAny())).captured.single
                as RequestTripEvent;
        final changed = fieldIndex == 0 ? event.pickup : event.dropoff;
        final unchanged = fieldIndex == 0 ? event.dropoff : event.pickup;
        expect(
          changed,
          const models.Location(
            lat: -17,
            lng: 30,
            address: 'New selected address',
          ),
        );
        expect(unchanged.address, predictions[1 - fieldIndex].description);
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      },
    );
  }

  testWidgets(
    'quick submit disabled until coordinates resolve; edits revoke readiness',
    (tester) async {
      dotenv.loadFromString(envString: 'GOOGLE_PLACES_API_KEY=test');
      final bloc = _MockTripBloc();
      when(() => bloc.state).thenReturn(const TripInitial());
      addTearDown(bloc.close);
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<TripManagementBloc>.value(
            value: bloc,
            child: const RideRequestPage(),
          ),
        ),
      );

      ElevatedButton button() => tester.widget(find.byType(ElevatedButton));
      final fields = tester
          .widgetList<GooglePlacesAutoCompleteTextFormField>(
            find.byType(GooglePlacesAutoCompleteTextFormField),
          )
          .toList();
      final pickup = Prediction(description: 'Pickup', placeId: 'pickup');
      final dropoff = Prediction(description: 'Dropoff', placeId: 'dropoff');
      fields[0].onSuggestionClicked!(pickup);
      fields[1].onSuggestionClicked!(dropoff);
      await tester.pump();
      expect(button().onPressed, isNull);
      pickup.lat = '-15';
      pickup.lng = '28';
      fields[0].onPredictionWithCoordinatesReceived!(pickup);
      await tester.pump();
      expect(button().onPressed, isNull);
      dropoff.lat = '-16';
      dropoff.lng = '29';
      fields[1].onPredictionWithCoordinatesReceived!(dropoff);
      await tester.pump();
      expect(button().onPressed, isNotNull);

      fields[0].textEditingController!.text = 'Edited pickup';
      await tester.pump();
      expect(button().onPressed, isNull);
      fields[0].onPredictionWithCoordinatesReceived!(pickup);
      await tester.pump();
      expect(button().onPressed, isNull);

      fields[0].onError?.call(Exception('private service error'));
      await tester.pump();
      expect(
        find.text('Location lookup failed. Please select the location again.'),
        findsOneWidget,
      );

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      fields[0].onPredictionWithCoordinatesReceived!(pickup);
      fields[1].onPredictionWithCoordinatesReceived!(dropoff);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Use my current location populates pickup address and submits GPS pickup',
    (tester) async {
      dotenv.loadFromString(envString: 'GOOGLE_PLACES_API_KEY=test');
      final bloc = _MockTripBloc();
      final locationRepo = _MockLocationRepository();
      const gpsPickup = models.Location(
        lat: -13.9626,
        lng: 33.7741,
        address: 'Kamuzu Procession Rd, Lilongwe',
      );
      const dropoffLocation = models.Location(
        lat: -13.9800,
        lng: 33.7900,
        address: 'Gateway Mall, Lilongwe',
      );
      when(() => bloc.state).thenReturn(const TripInitial());
      when(() => locationRepo.resolveCurrentLocation())
          .thenAnswer((_) async => gpsPickup);
      when(() => locationRepo.resolve(any())).thenReturn(dropoffLocation);
      addTearDown(bloc.close);

      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<TripManagementBloc>.value(
            value: bloc,
            child: RideRequestPage(locationRepository: locationRepo),
          ),
        ),
      );

      await tester.tap(find.text('Use my current location'));
      await tester.pumpAndSettle();

      final fields = tester
          .widgetList<GooglePlacesAutoCompleteTextFormField>(
            find.byType(GooglePlacesAutoCompleteTextFormField),
          )
          .toList();
      expect(
        fields[0].textEditingController!.text,
        'Kamuzu Procession Rd, Lilongwe',
      );

      final dropoffPrediction = Prediction(
        description: 'Gateway Mall, Lilongwe',
        placeId: 'gateway',
        lat: '-13.9800',
        lng: '33.7900',
      );
      fields[1].onSuggestionClicked!(dropoffPrediction);
      fields[1].onPredictionWithCoordinatesReceived!(dropoffPrediction);
      await tester.pump();

      final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      expect(button.onPressed, isNotNull);
      button.onPressed!();

      final event =
          verify(() => bloc.add(captureAny())).captured.single
              as RequestTripEvent;
      expect(event.pickup, gpsPickup);
      expect(event.dropoff, dropoffLocation);
    },
  );

  testWidgets('Use my current location failure displays user-safe message', (
    tester,
  ) async {
    dotenv.loadFromString(envString: 'GOOGLE_PLACES_API_KEY=test');
    final bloc = _MockTripBloc();
    final locationRepo = _MockLocationRepository();
    when(() => bloc.state).thenReturn(const TripInitial());
    when(() => locationRepo.resolveCurrentLocation()).thenThrow(
      const RiderLocationException(
        RiderLocationFailureReason.serviceDisabled,
        'Location services are off. Turn on GPS or enter your pickup manually.',
      ),
    );
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<TripManagementBloc>.value(
          value: bloc,
          child: RideRequestPage(locationRepository: locationRepo),
        ),
      ),
    );

    await tester.tap(find.text('Use my current location'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Location services are off. Turn on GPS or enter your pickup manually.',
      ),
      findsOneWidget,
    );
    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(button.onPressed, isNull);
  });

  testWidgets('initialPickup pre-populates pickup field', (tester) async {
    dotenv.loadFromString(envString: 'GOOGLE_PLACES_API_KEY=test');
    final bloc = _MockTripBloc();
    const initialPickup = models.Location(
      lat: -13.9626,
      lng: 33.7741,
      address: 'City Centre, Lilongwe',
    );
    when(() => bloc.state).thenReturn(const TripInitial());
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<TripManagementBloc>.value(
          value: bloc,
          child: const RideRequestPage(
            initialPickup: initialPickup,
            autoFocusDropoff: true,
          ),
        ),
      ),
    );
    await tester.pump();

    final fields = tester
        .widgetList<GooglePlacesAutoCompleteTextFormField>(
          find.byType(GooglePlacesAutoCompleteTextFormField),
        )
        .toList();
    expect(fields[0].textEditingController!.text, 'City Centre, Lilongwe');
  });
}
