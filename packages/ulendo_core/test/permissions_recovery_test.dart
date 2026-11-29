import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';
import 'package:ulendo_core/services/permissions_service.dart';

class FakePermissions implements PermissionsService {
  final statuses = <RideSharingPermission, PermissionStatus>{};
  bool canOpen = true;
  @override
  Future<PermissionStatus> getPermissionStatus(
    RideSharingPermission permission,
  ) async => statuses[permission] ?? PermissionStatus.granted;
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
}
