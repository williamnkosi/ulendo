import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:driver_app/account/driver_details_cubit.dart';
import 'package:driver_app/account/driver_details_page.dart';
import 'package:driver_app/account/driver_details_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_models/ulendo_models.dart';

class MockDetails extends Mock implements DriverDetailsRepository {}

void main() {
  const details = DriverDetails(
    driverId: 'driver',
    name: 'Jane Banda',
    vehicleMake: 'Toyota',
    vehicleModel: 'Corolla',
    vehicleColor: 'Silver',
    plate: 'ABC 123',
  );
  const fields = {
    'name': 'Jane Banda',
    'vehicleMake': 'Toyota',
    'vehicleModel': 'Corolla',
    'vehicleColor': 'Silver',
    'plate': 'ABC 123',
  };
  late MockDetails repository;
  setUp(() {
    repository = MockDetails();
    when(() => repository.driverId).thenReturn('driver');
    when(() => repository.load()).thenAnswer((_) async => details);
    when(() => repository.save(details)).thenAnswer((_) async {});
  });

  test('initial state is loading', () async {
    final cubit = DriverDetailsCubit(repository);
    expect(cubit.state, const DriverDetailsLoading());
    await cubit.close();
  });

  blocTest<DriverDetailsCubit, DriverDetailsState>(
    'loads saved identification',
    build: () => DriverDetailsCubit(repository),
    act: (cubit) => cubit.load(),
    expect: () => [
      const DriverDetailsLoading(),
      const DriverDetailsReady(details: details),
    ],
  );

  blocTest<DriverDetailsCubit, DriverDetailsState>(
    'load failure remains retryable',
    build: () {
      when(() => repository.load()).thenThrow(StateError('offline'));
      return DriverDetailsCubit(repository);
    },
    act: (cubit) => cubit.load(),
    expect: () => [
      const DriverDetailsLoading(),
      isA<DriverDetailsLoadFailure>(),
    ],
  );

  blocTest<DriverDetailsCubit, DriverDetailsState>(
    'saves complete details',
    build: () => DriverDetailsCubit(repository),
    seed: () => const DriverDetailsReady(),
    act: (cubit) => cubit.save(fields),
    expect: () => [
      const DriverDetailsSaving(),
      const DriverDetailsSaved(details),
    ],
    verify: (_) => verify(() => repository.save(details)).called(1),
  );

  blocTest<DriverDetailsCubit, DriverDetailsState>(
    'rejects missing plate before saving',
    build: () => DriverDetailsCubit(repository),
    seed: () => const DriverDetailsReady(),
    act: (cubit) => cubit.save({...fields, 'plate': ' '}),
    expect: () => [isA<DriverDetailsFailure>()],
    verify: (_) => verifyNever(() => repository.save(details)),
  );

  testWidgets('failed save retains entered text and permits retry', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    when(() => repository.load()).thenAnswer((_) async => null);
    when(() => repository.save(details)).thenThrow(StateError('offline'));
    await tester.pumpWidget(
      MaterialApp(home: DriverDetailsPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    final inputs = find.byType(TextField);
    final values = fields.values.toList();
    for (var i = 0; i < values.length; i++) {
      await tester.enterText(inputs.at(i), values[i]);
    }
    await tester.ensureVisible(find.text('Save details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save details'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Unable to save'), findsOneWidget);
    expect(
      tester.widget<TextField>(inputs.first).controller!.text,
      'Jane Banda',
    );
    final saved = Completer<void>();
    when(() => repository.save(details)).thenAnswer((_) => saved.future);
    await tester.ensureVisible(find.text('Save details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save details'));
    await tester.pump();
    expect(find.text('Saving…'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNull,
    );
    saved.complete();
    await tester.pumpAndSettle();
    expect(find.text('Details saved.'), findsOneWidget);
    verify(() => repository.save(details)).called(2);
  });
}
