import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ulendo_core/user_data/user_data_bloc.dart';
import 'package:ulendo_core/user_data/user_data_event.dart';
import 'package:ulendo_core/user_data/user_data_repository.dart';
import 'package:ulendo_core/user_data/user_data_state.dart';
import 'package:ulendo_models/ulendo_models.dart';

class MockProfiles extends Mock implements UserDataRepository {}

void main() {
  const incomplete = UserModel(uid: 'rider', email: 'rider@example.test');
  const saved = UserModel(
    uid: 'rider',
    email: 'rider@example.test',
    firstName: 'Jane',
    lastName: 'Banda',
    phoneNumber: '123',
  );
  const update = UserDataUpdated(
    uid: 'rider',
    firstName: 'Jane',
    lastName: 'Banda',
    phoneNumber: '123',
  );
  late MockProfiles repository;
  late StreamController<UserModel?> profiles;
  setUp(() {
    repository = MockProfiles();
    profiles = StreamController<UserModel?>.broadcast();
    when(() => repository.watchUser('rider'))
        .thenAnswer((_) => profiles.stream);
    when(
      () => repository.updateUser(
        uid: 'rider',
        firstName: 'Jane',
        lastName: 'Banda',
        phoneNumber: '123',
        profileImageUrl: null,
      ),
    ).thenAnswer((_) async {});
    when(() => repository.getUser('rider')).thenAnswer((_) async => saved);
  });
  tearDown(() => profiles.close());
  UserDataBloc build() => UserDataBloc(userDataRepository: repository);
  Future<void> load(UserDataBloc bloc, UserModel? value) async {
    bloc.add(const UserDataLoaded('rider'));
    await Future<void>.delayed(Duration.zero);
    final ready = bloc.stream.firstWhere(
      (s) =>
          s.status ==
          (value?.firstName.isNotEmpty == true
              ? UserDataStatus.success
              : UserDataStatus.incomplete),
    );
    profiles.add(value);
    await ready;
  }

  test('initial profile status is unknown', () async {
    final bloc = build();
    expect(bloc.state.status, UserDataStatus.initial);
    await bloc.close();
  });

  blocTest<UserDataBloc, UserDataState>(
    'stream errors retain known profile and recover on a later snapshot',
    build: build,
    act: (bloc) async {
      await load(bloc, saved);
      profiles.addError(StateError('Network unavailable'));
      await Future<void>.delayed(Duration.zero);
      profiles.add(saved);
    },
    expect: () => [
      const UserDataState(status: UserDataStatus.loading),
      const UserDataState(status: UserDataStatus.success, userProfile: saved),
      const UserDataState(
        status: UserDataStatus.loadFailure,
        userProfile: saved,
      ),
      const UserDataState(status: UserDataStatus.success, userProfile: saved),
    ],
  );

  blocTest<UserDataBloc, UserDataState>(
    'an initial read error is not a missing profile',
    build: build,
    act: (bloc) async {
      bloc.add(const UserDataLoaded('rider'));
      await Future<void>.delayed(Duration.zero);
      profiles.addError(StateError('Read denied'));
    },
    expect: () => [
      const UserDataState(status: UserDataStatus.loading),
      const UserDataState(status: UserDataStatus.loadFailure),
    ],
  );

  blocTest<UserDataBloc, UserDataState>(
    'only a confirmed missing document opens completion',
    build: build,
    act: (bloc) => load(bloc, null),
    expect: () => [
      const UserDataState(status: UserDataStatus.loading),
      const UserDataState(status: UserDataStatus.incomplete),
    ],
  );

  blocTest<UserDataBloc, UserDataState>(
    'save has a distinct phase and confirms returned profile',
    build: build,
    act: (bloc) async {
      await load(bloc, incomplete);
      bloc.add(update);
    },
    expect: () => [
      const UserDataState(status: UserDataStatus.loading),
      const UserDataState(
        status: UserDataStatus.incomplete,
        userProfile: incomplete,
      ),
      const UserDataState(
        status: UserDataStatus.saving,
        userProfile: incomplete,
      ),
      const UserDataState(status: UserDataStatus.success, userProfile: saved),
    ],
  );

  blocTest<UserDataBloc, UserDataState>(
    'unconfirmed save never fabricates a complete profile',
    setUp: () =>
        when(() => repository.getUser('rider')).thenAnswer((_) async => null),
    build: build,
    act: (bloc) async {
      await load(bloc, incomplete);
      bloc.add(update);
    },
    expect: () => [
      const UserDataState(status: UserDataStatus.loading),
      const UserDataState(
        status: UserDataStatus.incomplete,
        userProfile: incomplete,
      ),
      const UserDataState(
        status: UserDataStatus.saving,
        userProfile: incomplete,
      ),
      const UserDataState(
        status: UserDataStatus.failure,
        userProfile: incomplete,
      ),
    ],
  );

  test(
    'duplicate saves and stream updates cannot interrupt a pending save',
    () async {
      final bloc = build();
      addTearDown(bloc.close);
      await load(bloc, incomplete);
      final write = Completer<void>();
      when(
        () => repository.updateUser(
          uid: 'rider',
          firstName: 'Jane',
          lastName: 'Banda',
          phoneNumber: '123',
          profileImageUrl: null,
        ),
      ).thenAnswer((_) => write.future);
      bloc.add(update);
      await Future<void>.delayed(Duration.zero);
      bloc.add(update);
      profiles.add(incomplete);
      profiles.addError(StateError('Transient stream error'));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.status, UserDataStatus.saving);
      verify(
        () => repository.updateUser(
          uid: 'rider',
          firstName: 'Jane',
          lastName: 'Banda',
          phoneNumber: '123',
          profileImageUrl: null,
        ),
      ).called(1);
      final completed = bloc.stream.firstWhere(
        (s) => s.status == UserDataStatus.success,
      );
      write.complete();
      await completed;
    },
  );

  test(
    'clearing profile invalidates late save and old stream events',
    () async {
      final bloc = build();
      addTearDown(bloc.close);
      await load(bloc, incomplete);
      final result = Completer<UserModel?>();
      when(() => repository.getUser('rider')).thenAnswer((_) => result.future);
      bloc.add(update);
      await Future<void>.delayed(Duration.zero);
      final cleared = bloc.stream.firstWhere(
        (s) => s.status == UserDataStatus.initial,
      );
      bloc.add(const UserDataCleared());
      await cleared;
      result.complete(saved);
      bloc.add(const UserDataChanged(saved, generation: 1));
      bloc.add(const UserDataLoadFailed(1));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.status, UserDataStatus.initial);
      expect(bloc.state.userProfile, isNull);
    },
  );
}
