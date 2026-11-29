import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:logger/logger.dart';

import '../services/permissions_service.dart';

part 'permissions_event.dart';
part 'permissions_state.dart';

final _logger = Logger(
  printer: PrefixPrinter(
    PrettyPrinter(methodCount: 0),
    info: '[PermissionsBloc]',
    debug: '[PermissionsBloc]',
    warning: '[PermissionsBloc]',
    error: '[PermissionsBloc]',
  ),
);

/// PermissionsBloc handles permission requests and status tracking for ride-sharing
class PermissionsBloc extends Bloc<PermissionsEvent, PermissionsState> {
  final PermissionsService _permissionsService;
  bool _requestingDriver = false;
  bool _requestingRider = false;
  bool _checkingRider = false;

  PermissionsBloc({PermissionsService? permissionsService})
    : _permissionsService = permissionsService ?? PermissionsService(),
      super(const PermissionsInitial()) {
    _logger.i('PermissionsBloc created');
    on<RequestDriverPermissionsEvent>(_onRequestDriverPermissions);
    on<RequestRiderPermissionsEvent>(_onRequestRiderPermissions);
    on<CheckPermissionStatusEvent>(_onCheckPermissionStatus);
    on<CheckDriverPermissionsEvent>(_onCheckDriverPermissions);
    on<CheckRiderPermissionsEvent>(_onCheckRiderPermissions);
    on<OpenAppSettingsEvent>(_onOpenAppSettings);
  }

  /// Handle driver permissions request
  Future<void> _onRequestDriverPermissions(
    RequestDriverPermissionsEvent event,
    Emitter<PermissionsState> emit,
  ) async {
    if (_requestingDriver) return;
    _requestingDriver = true;
    try {
      _logger.i('_onRequestDriverPermissions called');
      emit(const PermissionsLoading());

      final results = await _permissionsService.requestPermissions(
        PermissionsService.driverPermissions,
      );

      _logger.d('Driver permissions results: $results');

      final granted = results.entries
          .where((e) => e.value)
          .map((e) => e.key)
          .toList();
      final denied = results.entries
          .where((e) => !e.value)
          .map((e) => e.key)
          .toList();

      emit(
        PermissionsSuccess(
          grantedPermissions: granted,
          deniedPermissions: denied,
        ),
      );

      if (denied.isEmpty) {
        emit(const PermissionsDriverGranted());
      }
    } catch (e) {
      _logger.e('Error in _onRequestDriverPermissions: $e');
      emit(PermissionsError(message: 'Failed to request permissions: $e'));
    } finally {
      _requestingDriver = false;
    }
  }

  /// Handle rider permissions request
  Future<void> _onRequestRiderPermissions(
    RequestRiderPermissionsEvent event,
    Emitter<PermissionsState> emit,
  ) async {
    if (_requestingRider) return;
    _requestingRider = true;
    try {
      _logger.i('_onRequestRiderPermissions called');
      emit(const PermissionsLoading());

      _logger.d(
        'Requesting rider permissions: ${PermissionsService.riderPermissions.map((p) => p.name).toList()}',
      );

      final results = await _permissionsService.requestPermissions(
        PermissionsService.riderPermissions,
      );

      _logger.d('Rider permissions results: $results');

      final granted = results.entries
          .where((e) => e.value)
          .map((e) => e.key)
          .toList();
      final denied = results.entries
          .where((e) => !e.value)
          .map((e) => e.key)
          .toList();

      _logger.d('Granted: ${granted.map((p) => p.name).toList()}');
      _logger.d('Denied: ${denied.map((p) => p.name).toList()}');

      emit(
        PermissionsSuccess(
          grantedPermissions: granted,
          deniedPermissions: denied,
        ),
      );

      if (denied.isEmpty) {
        _logger.i('All rider permissions granted');
        emit(const PermissionsRiderGranted());
      }
    } catch (e) {
      _logger.e('Error in _onRequestRiderPermissions: $e');
      emit(PermissionsError(message: 'Failed to request permissions: $e'));
    } finally {
      _requestingRider = false;
    }
  }

  /// Handle checking single permission status
  Future<void> _onCheckPermissionStatus(
    CheckPermissionStatusEvent event,
    Emitter<PermissionsState> emit,
  ) async {
    try {
      final status = await _permissionsService.getPermissionStatus(
        event.permission,
      );
      emit(PermissionsChecked(permission: event.permission, status: status));
    } catch (e) {
      emit(PermissionsError(message: 'Failed to check permission: $e'));
    }
  }

  /// Handle checking all driver permissions
  Future<void> _onCheckDriverPermissions(
    CheckDriverPermissionsEvent event,
    Emitter<PermissionsState> emit,
  ) async {
    if (_requestingDriver) return;
    try {
      final granted = <RideSharingPermission>[];
      final denied = <RideSharingPermission>[];
      for (final permission in PermissionsService.driverPermissions) {
        final status = await _permissionsService.getPermissionStatus(
          permission,
        );
        (status.isGranted ? granted : denied).add(permission);
      }
      emit(
        denied.isEmpty
            ? const PermissionsDriverGranted()
            : PermissionsSuccess(
                grantedPermissions: granted,
                deniedPermissions: denied,
              ),
      );
    } catch (e) {
      emit(PermissionsError(message: 'Failed to check permissions: $e'));
    }
  }

  /// Handle checking all rider permissions
  Future<void> _onCheckRiderPermissions(
    CheckRiderPermissionsEvent event,
    Emitter<PermissionsState> emit,
  ) async {
    if (_requestingRider || _checkingRider) return;
    _checkingRider = true;
    try {
      emit(const PermissionsLoading());
      final granted = <RideSharingPermission>[];
      final denied = <RideSharingPermission>[];
      for (final permission in PermissionsService.riderPermissions) {
        final status = await _permissionsService.getPermissionStatus(
          permission,
        );
        (status.isGranted ? granted : denied).add(permission);
      }
      if (denied.isEmpty) {
        emit(const PermissionsRiderGranted());
      } else {
        emit(
          PermissionsSuccess(
            grantedPermissions: granted,
            deniedPermissions: denied,
          ),
        );
      }
    } catch (e) {
      emit(PermissionsError(message: 'Failed to check permissions: $e'));
    } finally {
      _checkingRider = false;
    }
  }

  /// Handle opening app settings
  Future<void> _onOpenAppSettings(
    OpenAppSettingsEvent event,
    Emitter<PermissionsState> emit,
  ) async {
    try {
      final opened = await _permissionsService.openAppSettings();
      if (!opened) {
        emit(
          const PermissionsError(
            message:
                'Unable to open Settings. Open your phone Settings manually.',
          ),
        );
      }
    } catch (e) {
      emit(PermissionsError(message: 'Failed to open app settings: $e'));
    }
  }
}
