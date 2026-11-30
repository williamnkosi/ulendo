import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    as maps;
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/rider_shell/rider_profile_gate.dart';
import 'package:rider_app/home/rider_permission_setup.dart';
import 'package:rider_app/trip_management_bloc/index.dart';
import 'package:rider_app/trip_management_bloc/trip_management_repository.dart';
import 'package:ulendo_core/user_data/user_data_bloc.dart';
import 'package:ulendo_core/user_data/user_data_event.dart';
import 'package:ulendo_core/user_data/user_data_repository.dart';
import 'package:ulendo_core/user_data/user_data_state.dart';
import 'package:ulendo_models/ulendo_models.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';

class MockProfiles extends Mock implements UserDataRepository {}

class MockTrips extends Mock implements TripManagementRepository {}

class MockPermissions extends Mock implements PermissionsBloc {}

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

void main() {
  const incomplete = UserModel(uid: 'rider', email: 'rider@example.test');
  const complete = UserModel(
    uid: 'rider',
    email: 'rider@example.test',
    firstName: 'Jane',
    lastName: 'Banda',
    phoneNumber: '0991234567',
  );
  const accepted = ActiveTrip(
    rideId: 'ride-123',
    riderId: 'rider',
    driverId: 'driver',
    status: RideStatus.accepted,
    pickup: Location(lat: 0, lng: 0, address: 'Pickup'),
    dropoff: Location(lat: 1, lng: 1, address: 'Destination'),
  );
  late MockProfiles repository;
  late StreamController<UserModel?> profiles;
  late StreamController<String?> pointers;
  late StreamController<ActiveTrip?> snapshots;
  late UserDataBloc profile;
  late TripManagementBloc trip;

  Future<void> render(
    WidgetTester tester, {
    bool permissionsGranted = true,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final previous = maps.GoogleMapsFlutterPlatform.instance;
    maps.GoogleMapsFlutterPlatform.instance = FakeMaps();
    addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
    repository = MockProfiles();
    profiles = StreamController<UserModel?>.broadcast();
    pointers = StreamController<String?>();
    snapshots = StreamController<ActiveTrip?>.broadcast();
    when(() => repository.watchUser('rider'))
        .thenAnswer((_) => profiles.stream);
    when(
      () => repository.updateUser(
        uid: 'rider',
        firstName: 'Jane',
        lastName: 'Banda',
        phoneNumber: '0991234567',
        profileImageUrl: '',
      ),
    ).thenAnswer((_) async {});
    when(() => repository.getUser('rider')).thenAnswer((_) async => complete);
    final rides = MockTrips();
    when(() => rides.watchActiveRideId()).thenAnswer((_) => pointers.stream);
    when(() => rides.watchTrip(rideId: 'ride-123'))
        .thenAnswer((_) => snapshots.stream);
    profile = UserDataBloc(userDataRepository: repository)
      ..add(const UserDataLoaded('rider'));
    trip = TripManagementBloc(repository: rides);
    final permissions = MockPermissions();
    when(() => permissions.state).thenReturn(
      permissionsGranted
          ? const PermissionsRiderGranted()
          : const PermissionsInitial(),
    );
    when(() => permissions.stream)
        .thenAnswer((_) => const Stream<PermissionsState>.empty());
    addTearDown(() async {
      await profile.close();
      await trip.close();
      await profiles.close();
      await pointers.close();
      await snapshots.close();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: MultiBlocProvider(
          providers: [
            BlocProvider.value(value: profile),
            BlocProvider.value(value: trip),
            BlocProvider<PermissionsBloc>.value(value: permissions),
          ],
          child: const RiderProfileGate(
            userId: 'rider',
            email: 'rider@example.test',
            child: RiderPermissionSetup(
              child: Scaffold(body: Text('Rider home')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'profile read failure offers retry instead of account completion',
    (tester) async {
      await render(tester);
      profiles.addError(StateError('Read denied'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Unable to load your profile'),
        findsOneWidget,
      );
      expect(find.text('Complete Your Profile'), findsNothing);
      expect(find.text('Sign out'), findsOneWidget);
      await tester.tap(find.text('Retry profile'));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
      });
      profiles.add(complete);
      await tester.pumpAndSettle();
      expect(find.text('Rider home'), findsOneWidget);
      verify(() => repository.watchUser('rider')).called(2);
    },
  );

  testWidgets('invalid profile details do not start saving', (tester) async {
    await render(tester);
    profiles.add(incomplete);
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), '123');
    await tester.enterText(fields.at(2), '   ');
    await tester.enterText(fields.at(3), 'abc123');
    await tester.ensureVisible(find.text('Save and Continue'));
    await tester.tap(find.text('Save and Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid name'), findsOneWidget);
    expect(find.text('Name is required'), findsOneWidget);
    expect(find.text('Enter a phone number with 7–15 digits'), findsOneWidget);
    expect(profile.state.status, UserDataStatus.incomplete);
  });

  testWidgets('save failure retains edited details and supports another save', (
    tester,
  ) async {
    await render(tester);
    profiles.add(incomplete);
    await tester.pumpAndSettle();
    expect(find.text('Sign out'), findsOneWidget);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), 'Jane');
    await tester.enterText(fields.at(2), 'Banda');
    await tester.enterText(fields.at(3), '0991234567');
    // Another profile snapshot must not overwrite a draft being edited.
    profiles.add(incomplete.copyWith(firstName: 'Server value'));
    await tester.pump();
    expect(tester.widget<TextFormField>(fields.at(1)).controller!.text, 'Jane');
    final write = Completer<void>();
    when(
      () => repository.updateUser(
        uid: 'rider',
        firstName: 'Jane',
        lastName: 'Banda',
        phoneNumber: '0991234567',
        profileImageUrl: '',
      ),
    ).thenAnswer((_) => write.future);
    await tester.ensureVisible(find.text('Save and Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save and Continue'));
    await tester.pump();
    expect(find.text('Saving...'), findsOneWidget);
    expect(find.text('Complete Your Profile'), findsOneWidget);
    expect(tester.widget<TextFormField>(fields.at(1)).enabled, isFalse);
    write.completeError(StateError('Offline'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your details are still here'), findsOneWidget);
    expect(tester.widget<TextFormField>(fields.at(1)).controller!.text, 'Jane');
    expect(
      tester.widget<TextFormField>(fields.at(2)).controller!.text,
      'Banda',
    );
    expect(
      tester.widget<TextFormField>(fields.at(3)).controller!.text,
      '0991234567',
    );
    when(
      () => repository.updateUser(
        uid: 'rider',
        firstName: 'Jane',
        lastName: 'Banda',
        phoneNumber: '0991234567',
        profileImageUrl: '',
      ),
    ).thenAnswer((_) async {});
    await tester.ensureVisible(find.text('Save and Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save and Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Rider home'), findsOneWidget);
  });

  testWidgets(
    'restored active ride remains visible through profile errors and incompleteness',
    (tester) async {
      await render(tester, permissionsGranted: false);
      pointers.add('ride-123');
      await tester.pump();
      expect(find.text('Loading your ride'), findsOneWidget);
      profiles.addError(StateError('Offline'));
      await tester.pump();
      snapshots.add(accepted);
      await tester.pump();
      expect(find.text('Driver on the way'), findsOneWidget);
      expect(find.text('Set up ride permissions'), findsNothing);
      expect(find.text('Retry profile'), findsNothing);
      profiles.add(incomplete);
      await tester.pump();
      expect(find.text('Driver on the way'), findsOneWidget);
      expect(find.text('Complete Your Profile'), findsNothing);
      snapshots.add(accepted.copyWith(status: RideStatus.completed));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Back to Home'));
      await tester.tap(find.text('Back to Home'));
      await tester.pumpAndSettle();
      expect(find.text('Complete Your Profile'), findsOneWidget);
    },
  );

  testWidgets(
    'stalled save becomes retryable without accepting a late result',
    (tester) async {
      await render(tester);
      profiles.add(incomplete);
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(1), 'Jane');
      await tester.enterText(fields.at(2), 'Banda');
      await tester.enterText(fields.at(3), '0991234567');
      final write = Completer<void>();
      when(
        () => repository.updateUser(
          uid: 'rider',
          firstName: 'Jane',
          lastName: 'Banda',
          phoneNumber: '0991234567',
          profileImageUrl: '',
        ),
      ).thenAnswer((_) => write.future);
      await tester.ensureVisible(find.text('Save and Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save and Continue'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Your details are still here'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextFormField>(fields.at(1)).controller!.text,
        'Jane',
      );
      expect(tester.widget<TextFormField>(fields.at(1)).enabled, isTrue);
      write.complete();
      await tester.pump();
      expect(profile.state.status, UserDataStatus.failure);
      expect(find.text('Rider home'), findsNothing);
    },
  );

  testWidgets(
    'a stream failure during editing retains the draft through profile retry',
    (tester) async {
      await render(tester);
      profiles.add(incomplete);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(1), 'Draft name');
      profiles.addError(StateError('Offline'));
      await tester.pumpAndSettle();
      expect(find.text('Retry profile'), findsOneWidget);
      await tester.tap(find.text('Retry profile'));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
      });
      profiles.add(incomplete);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).at(1))
            .controller!
            .text,
        'Draft name',
      );
    },
  );
}
