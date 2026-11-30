import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:rider_app/home/rider_permission_setup.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';
import 'package:ulendo_core/services/permissions_service.dart';

class _Permissions implements PermissionsService {
  bool granted = false;
  bool settingsOpen = true;
  int requests = 0;
  int checks = 0;

  @override
  Future<PermissionStatus> getPermissionStatus(
    RideSharingPermission permission,
  ) async {
    checks++;
    return granted ? PermissionStatus.granted : PermissionStatus.denied;
  }

  @override
  Future<Map<RideSharingPermission, bool>> requestPermissions(
    List<RideSharingPermission> permissions,
  ) async {
    requests++;
    expect(permissions, PermissionsService.riderPermissions);
    return {for (final permission in permissions) permission: granted};
  }

  @override
  Future<bool> openAppSettings() async => settingsOpen;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Permissions service;
  late PermissionsBloc bloc;

  setUp(() {
    service = _Permissions();
    bloc = PermissionsBloc(permissionsService: service);
  });
  tearDown(() => bloc.close());

  Future<void> mount(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      BlocProvider.value(
        value: bloc,
        child: const MaterialApp(
          home: RiderPermissionSetup(child: Scaffold(body: Text('Rider home'))),
        ),
      ),
    );
    bloc.add(const CheckRiderPermissionsEvent());
    await tester.pumpAndSettle();
  }

  testWidgets('explains access before explicit permission request', (
    tester,
  ) async {
    await mount(tester);
    expect(find.text('Location while using the app'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(
      find.textContaining('Both permissions are optional'),
      findsOneWidget,
    );
    expect(service.requests, 0);
    await tester.tap(find.text('Enable permissions'));
    await tester.pumpAndSettle();
    expect(service.requests, 1);
    expect(find.text('Continue to Home'), findsOneWidget);
    expect(find.text('Rider home'), findsNothing);
  });

  testWidgets('skip opens home without requesting access', (tester) async {
    await mount(tester);
    await tester.tap(find.text('Continue to Home'));
    await tester.pumpAndSettle();
    expect(service.requests, 0);
    expect(find.text('Rider home'), findsOneWidget);
  });

  testWidgets('existing grants bypass setup without a new request', (
    tester,
  ) async {
    service.granted = true;
    await mount(tester);
    expect(find.text('Rider home'), findsOneWidget);
    expect(service.requests, 0);
  });

  testWidgets('Settings failure stays readable and returning rechecks grants', (
    tester,
  ) async {
    service.settingsOpen = false;
    await mount(tester);
    await tester.tap(find.text('App settings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Unable to open Settings'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    service.granted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(service.checks, 4);
    expect(find.text('Rider home'), findsOneWidget);
    expect(service.requests, 0);
  });
}
