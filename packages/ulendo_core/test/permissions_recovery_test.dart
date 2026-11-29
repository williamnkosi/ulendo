import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';
import 'package:ulendo_core/services/permissions_service.dart';

class FakePermissions implements PermissionsService {
  final statuses = <RideSharingPermission, PermissionStatus>{};
  bool canOpen = true;
  int checks = 0;
  int requests = 0;
  Completer<Map<RideSharingPermission, bool>>? pendingRequest;
  @override
  Future<PermissionStatus> getPermissionStatus(
    RideSharingPermission permission,
  ) async {
    checks++;
    return statuses[permission] ?? PermissionStatus.granted;
  }

  @override
  Future<Map<RideSharingPermission, bool>> requestPermissions(
    List<RideSharingPermission> permissions,
  ) async {
    requests++;
    if (pendingRequest != null) return pendingRequest!.future;
    return {
      for (final permission in permissions)
        permission:
            (statuses[permission] ?? PermissionStatus.granted).isGranted,
    };
  }

  @override
  Future<bool> openAppSettings() async => canOpen;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Settings delegates to the platform once instead of recursing',
    () async {
      const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
      var calls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'openAppSettings');
            calls++;
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      expect(await PermissionsService().openAppSettings(), isTrue);
      expect(calls, 1);
    },
  );

  test(
    'rechecking reports actual denials and recovers after settings change',
    () async {
      final service = FakePermissions();
      service.statuses[RideSharingPermission.backgroundLocation] =
          PermissionStatus.denied;
      final bloc = PermissionsBloc(permissionsService: service);
      addTearDown(bloc.close);
      final denied = bloc.stream.firstWhere(
        (state) => state is PermissionsSuccess,
      );
      bloc.add(const CheckDriverPermissionsEvent());
      final result = await denied as PermissionsSuccess;
      expect(result.deniedPermissions, [
        RideSharingPermission.backgroundLocation,
      ]);
      expect(
        result.grantedPermissions,
        contains(RideSharingPermission.fineLocation),
      );
      service.statuses.clear();
      final restored = bloc.stream.firstWhere(
        (state) => state is PermissionsDriverGranted,
      );
      bloc.add(const CheckDriverPermissionsEvent());
      await restored;
    },
  );

  test('failure to open Settings is reported', () async {
    final service = FakePermissions()..canOpen = false;
    final bloc = PermissionsBloc(permissionsService: service);
    addTearDown(bloc.close);
    final error = bloc.stream.firstWhere((state) => state is PermissionsError);
    bloc.add(const OpenAppSettingsEvent());
    expect(
      (await error as PermissionsError).message,
      contains('Unable to open Settings'),
    );
  });

  test(
    'rider recheck preserves granted permissions and recovers after Settings',
    () async {
      final service = FakePermissions();
      service.statuses[RideSharingPermission.notifications] =
          PermissionStatus.permanentlyDenied;
      final bloc = PermissionsBloc(permissionsService: service);
      addTearDown(bloc.close);
      final denied = bloc.stream.firstWhere((s) => s is PermissionsSuccess);
      bloc.add(const CheckRiderPermissionsEvent());
      final state = await denied as PermissionsSuccess;
      expect(state.grantedPermissions, [RideSharingPermission.fineLocation]);
      expect(state.deniedPermissions, [RideSharingPermission.notifications]);
      service.statuses.clear();
      final granted = bloc.stream.firstWhere(
        (s) => s is PermissionsRiderGranted,
      );
      bloc.add(const CheckRiderPermissionsEvent());
      await granted;
    },
  );

  test('rider resume checks and repeated requests do not overlap the permission prompt', () async {
    final service = FakePermissions()..pendingRequest = Completer();
    final bloc = PermissionsBloc(permissionsService: service);
    addTearDown(bloc.close);
    final loading = bloc.stream.firstWhere((s) => s is PermissionsLoading);
    bloc.add(const RequestRiderPermissionsEvent());
    await loading;
    bloc.add(const CheckRiderPermissionsEvent());
    bloc.add(const RequestRiderPermissionsEvent());
    await Future<void>.delayed(Duration.zero);
    expect(service.requests, 1);
    expect(service.checks, 0);
    final denied = bloc.stream.firstWhere((s) => s is PermissionsSuccess);
    service.pendingRequest!.complete({
      RideSharingPermission.fineLocation: false,
      RideSharingPermission.notifications: true,
    });
    expect((await denied as PermissionsSuccess).deniedPermissions, [
      RideSharingPermission.fineLocation,
    ]);
  });
}
