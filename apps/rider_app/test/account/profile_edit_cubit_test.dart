import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/account/profile_edit_cubit.dart';
import 'package:ulendo_core/user_data/user_data_repository.dart';
import 'package:ulendo_models/ulendo_models.dart';

class _MockUserDataRepository extends Mock implements UserDataRepository {}

void main() {
  const updated = UserModel(
    uid: 'rider-1',
    email: 'rider@example.test',
    firstName: 'Chisomo',
    lastName: 'Phiri',
    phoneNumber: '+265991234567',
  );

  late _MockUserDataRepository repository;

  setUp(() {
    repository = _MockUserDataRepository();
  });

  test('initial state is idle', () {
    final cubit = ProfileEditCubit(userDataRepository: repository);
    expect(cubit.state, const ProfileEditState.idle());
    return cubit.close();
  });

  blocTest<ProfileEditCubit, ProfileEditState>(
    'trims fields, updates profile, fetches confirmation, and emits success',
    build: () {
      when(
        () => repository.updateUser(
          uid: 'rider-1',
          firstName: 'Chisomo',
          lastName: 'Phiri',
          phoneNumber: '+265991234567',
          profileImageUrl: '',
        ),
      ).thenAnswer((_) async {});
      when(() => repository.getUser('rider-1'))
          .thenAnswer((_) async => updated);
      return ProfileEditCubit(userDataRepository: repository);
    },
    act: (cubit) => cubit.saveProfile(
      uid: 'rider-1',
      firstName: '  Chisomo ',
      lastName: ' Phiri  ',
      phoneNumber: ' +265991234567 ',
      profileImageUrl: '',
    ),
    expect: () => const [
      ProfileEditState.saving(),
      ProfileEditState.success(updated),
    ],
    verify: (_) {
      verify(
        () => repository.updateUser(
          uid: 'rider-1',
          firstName: 'Chisomo',
          lastName: 'Phiri',
          phoneNumber: '+265991234567',
          profileImageUrl: '',
        ),
      ).called(1);
      verify(() => repository.getUser('rider-1')).called(1);
    },
  );

  blocTest<ProfileEditCubit, ProfileEditState>(
    'emits failure when updateUser throws',
    build: () {
      when(
        () => repository.updateUser(
          uid: any(named: 'uid'),
          firstName: any(named: 'firstName'),
          lastName: any(named: 'lastName'),
          phoneNumber: any(named: 'phoneNumber'),
          profileImageUrl: any(named: 'profileImageUrl'),
        ),
      ).thenThrow(StateError('Offline'));
      return ProfileEditCubit(userDataRepository: repository);
    },
    act: (cubit) => cubit.saveProfile(
      uid: 'rider-1',
      firstName: 'Chisomo',
      lastName: 'Phiri',
      phoneNumber: '+265991234567',
    ),
    expect: () => const [
      ProfileEditState.saving(),
      ProfileEditState.failure(
        'Unable to save your profile. Please try again.',
      ),
    ],
  );

  blocTest<ProfileEditCubit, ProfileEditState>(
    'emits failure when getUser returns null after update',
    build: () {
      when(
        () => repository.updateUser(
          uid: any(named: 'uid'),
          firstName: any(named: 'firstName'),
          lastName: any(named: 'lastName'),
          phoneNumber: any(named: 'phoneNumber'),
          profileImageUrl: any(named: 'profileImageUrl'),
        ),
      ).thenAnswer((_) async {});
      when(() => repository.getUser('rider-1')).thenAnswer((_) async => null);
      return ProfileEditCubit(userDataRepository: repository);
    },
    act: (cubit) => cubit.saveProfile(
      uid: 'rider-1',
      firstName: 'Chisomo',
      lastName: 'Phiri',
      phoneNumber: '+265991234567',
    ),
    expect: () => const [
      ProfileEditState.saving(),
      ProfileEditState.failure(
        'Unable to save your profile. Please try again.',
      ),
    ],
  );

  blocTest<ProfileEditCubit, ProfileEditState>(
    'emits failure when saveProfile times out',
    build: () {
      when(
        () => repository.updateUser(
          uid: any(named: 'uid'),
          firstName: any(named: 'firstName'),
          lastName: any(named: 'lastName'),
          phoneNumber: any(named: 'phoneNumber'),
          profileImageUrl: any(named: 'profileImageUrl'),
        ),
      ).thenAnswer((_) => Completer<void>().future);
      return ProfileEditCubit(
        userDataRepository: repository,
        timeout: const Duration(milliseconds: 20),
      );
    },
    act: (cubit) => cubit.saveProfile(
      uid: 'rider-1',
      firstName: 'Chisomo',
      lastName: 'Phiri',
      phoneNumber: '+265991234567',
    ),
    wait: const Duration(milliseconds: 50),
    expect: () => const [
      ProfileEditState.saving(),
      ProfileEditState.failure(
        'Unable to save your profile. Please try again.',
      ),
    ],
  );

  test('ignores concurrent saveProfile calls while saving', () async {
    final pending = Completer<void>();
    when(
      () => repository.updateUser(
        uid: any(named: 'uid'),
        firstName: any(named: 'firstName'),
        lastName: any(named: 'lastName'),
        phoneNumber: any(named: 'phoneNumber'),
        profileImageUrl: any(named: 'profileImageUrl'),
      ),
    ).thenAnswer((_) => pending.future);
    when(() => repository.getUser('rider-1')).thenAnswer((_) async => updated);
    final cubit = ProfileEditCubit(userDataRepository: repository);
    addTearDown(cubit.close);

    final first = cubit.saveProfile(
      uid: 'rider-1',
      firstName: 'Chisomo',
      lastName: 'Phiri',
      phoneNumber: '+265991234567',
    );
    final second = cubit.saveProfile(
      uid: 'rider-1',
      firstName: 'Other',
      lastName: 'Name',
      phoneNumber: '+265991111111',
    );
    expect(cubit.state, const ProfileEditState.saving());

    pending.complete();
    await Future.wait([first, second]);

    expect(cubit.state, const ProfileEditState.success(updated));
    verify(
      () => repository.updateUser(
        uid: 'rider-1',
        firstName: 'Chisomo',
        lastName: 'Phiri',
        phoneNumber: '+265991234567',
        profileImageUrl: null,
      ),
    ).called(1);
  });
}
