import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rider_app/rider_shell/rider_registration_signals.dart';
import 'package:ulendo_core/messaging/messaging.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';

class _Permissions extends Mock implements PermissionsBloc {}

class _Tokens implements DeviceTokenService {
  final events = StreamController<String>.broadcast(sync: true);
  String? availableToken;
  int acquisitions = 0;
  @override
  String get platform => 'android';
  @override
  Stream<String> get refreshes => events.stream;
  @override
  Future<String?> acquire() async {
    acquisitions++;
    return availableToken;
  }

  @override
  Future<void> delete() async {}
}

class _Registrations implements DeviceRegistrationRepository {
  final writes = <String>[];
  @override
  Future<void> register({
    required String uid,
    required String token,
    required String registrationId,
    required String platform,
    String? previousToken,
  }) async => writes.add('$uid:$token');

  @override
  Future<void> unregister({
    required String uid,
    required String token,
    required String registrationId,
  }) async {}
}

void main() {
  late _Permissions permissions;
  late StreamController<PermissionsState> states;

  setUp(() {
    permissions = _Permissions();
    states = StreamController<PermissionsState>.broadcast(sync: true);
    when(() => permissions.state).thenReturn(const PermissionsInitial());
    when(() => permissions.stream).thenAnswer((_) => states.stream);
  });
  tearDown(() => states.close());

  testWidgets('resume uses latest callback once and removes observer', (
    tester,
  ) async {
    var first = 0;
    var second = 0;
    Future<void> mount(VoidCallback retry) => tester.pumpWidget(
      RiderRegistrationResumeListener(onRetry: retry, child: const SizedBox()),
    );
    await mount(() => first++);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(first, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(first, 1);
    await mount(() => second++);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(first, 1);
    expect(second, 1);
    await tester.pumpWidget(const SizedBox());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(second, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'permission signals filter states and preserve injected ownership',
    (tester) async {
      var first = 0;
      var second = 0;
      Future<void> mount(VoidCallback retry) => tester.pumpWidget(
        RiderRegistrationPermissionListener(
          bloc: permissions,
          onRetry: retry,
          child: const SizedBox(),
        ),
      );
      await mount(() => first++);
      expect(first, 0);
      for (final state in [
        const PermissionsInitial(),
        const PermissionsLoading(),
        const PermissionsError(message: 'optional access unavailable'),
        const PermissionsDriverGranted(),
      ]) {
        states.add(state);
      }
      expect(first, 0);
      states.add(const PermissionsRiderGranted());
      expect(first, 1);
      await mount(() => second++);
      states.add(
        const PermissionsSuccess(grantedPermissions: [], deniedPermissions: []),
      );
      expect(first, 1);
      expect(second, 1);
      await tester.pumpWidget(const SizedBox());
      expect(states.hasListener, isFalse);
      states.add(const PermissionsRiderGranted());
      expect(second, 1);
      verifyNever(() => permissions.close());
    },
  );

  testWidgets('provider listener detaches old bloc when provider changes', (
    tester,
  ) async {
    var retries = 0;
    final nextBloc = _Permissions();
    final nextStates = StreamController<PermissionsState>.broadcast(sync: true);
    when(() => nextBloc.state).thenReturn(const PermissionsInitial());
    when(() => nextBloc.stream).thenAnswer((_) => nextStates.stream);
    addTearDown(nextStates.close);
    Future<void> mount(PermissionsBloc bloc) => tester.pumpWidget(
      BlocProvider<PermissionsBloc>.value(
        value: bloc,
        child: RiderRegistrationPermissionListener(
          onRetry: () => retries++,
          child: const SizedBox(),
        ),
      ),
    );
    await mount(permissions);
    states.add(const PermissionsRiderGranted());
    expect(retries, 1);
    await mount(nextBloc);
    expect(states.hasListener, isFalse);
    states.add(const PermissionsRiderGranted());
    expect(retries, 1);
    nextStates.add(const PermissionsRiderGranted());
    expect(retries, 2);
    await tester.pumpWidget(const SizedBox());
    expect(nextStates.hasListener, isFalse);
    verifyNever(() => permissions.close());
    verifyNever(() => nextBloc.close());
  });

  testWidgets('resume and permission grants recover without duplicate writes', (
    tester,
  ) async {
    final tokens = _Tokens();
    final api = _Registrations();
    final registration = RiderDeviceRegistration(
      tokens: tokens,
      registrations: api,
      currentUid: () => 'rider',
      authChanges: const Stream<String?>.empty(),
    );
    addTearDown(() async {
      await registration.dispose();
      await tokens.events.close();
    });
    registration.start();
    await tester.pumpWidget(
      RiderRegistrationResumeListener(
        onRetry: registration.retry,
        child: RiderRegistrationPermissionListener(
          bloc: permissions,
          onRetry: registration.retry,
          child: const SizedBox(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(registration.status, DeviceRegistrationStatus.unavailable);
    expect(api.writes, isEmpty);
    tokens.availableToken = 'ready';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    states.add(
      const PermissionsSuccess(grantedPermissions: [], deniedPermissions: []),
    );
    states.add(const PermissionsRiderGranted());
    await tester.pumpAndSettle();
    expect(registration.status, DeviceRegistrationStatus.registered);
    expect(api.writes, ['rider:ready']);
    expect(tokens.events.hasListener, isTrue);
    final acquisitions = tokens.acquisitions;
    await tester.pumpWidget(const SizedBox());
    // Signal wrappers own listeners only; they do not dispose the repository.
    expect(tokens.events.hasListener, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    states.add(const PermissionsRiderGranted());
    await tester.pumpAndSettle();
    expect(tokens.acquisitions, acquisitions);
    expect(api.writes, ['rider:ready']);
  });
}
