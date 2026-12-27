import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_core/messaging/fcm_service.dart';

part 'rider_notification_cubit.freezed.dart';

@freezed
abstract class RiderRideAlert with _$RiderRideAlert {
  const factory RiderRideAlert({
    required String rideId,
    required String title,
    required String body,
    String? status,
    required int sequence,
  }) = _RiderRideAlert;
}

@freezed
sealed class RiderNotificationState with _$RiderNotificationState {
  const factory RiderNotificationState.idle() = RiderNotificationIdle;
  const factory RiderNotificationState.foregroundAlert({
    required RiderRideAlert alert,
  }) = RiderNotificationForegroundAlert;
  const factory RiderNotificationState.routeToTrip({
    required RiderRideAlert alert,
  }) = RiderNotificationRouteToTrip;
}

/// Handles foreground, background, and terminated rider ride-event FCM alerts.
class RiderNotificationCubit extends Cubit<RiderNotificationState> {
  RiderNotificationCubit({
    required this._fcmService,
    required this._expectedUid,
    required this._currentUid,
    this._disposeService = true,
  }) : super(const RiderNotificationState.idle());

  static final _validRideId = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');

  final FCMService _fcmService;
  final String _expectedUid;
  final String? Function() _currentUid;
  final bool _disposeService;
  bool _started = false;
  int _sequence = 0;

  Future<void> start() async {
    if (isClosed || _started) return;
    _started = true;
    _fcmService.setupForegroundMessageHandler(_onForegroundMessage);
    _fcmService.setupMessageOpenedHandler(_onOpenedMessage);
    try {
      final initial = await _fcmService.getInitialMessage();
      if (initial != null && !isClosed) {
        _onOpenedMessage(initial);
      }
    } catch (_) {
      // Initial message lookup is best effort and must not block the shell.
    }
  }

  void _onForegroundMessage(RemoteMessage message) {
    if (isClosed) return;
    final alert = _parseAlert(message);
    if (alert == null) return;
    emit(RiderNotificationState.foregroundAlert(alert: alert));
  }

  void _onOpenedMessage(RemoteMessage message) {
    if (isClosed) return;
    final alert = _parseAlert(message);
    if (alert == null) return;
    emit(RiderNotificationState.routeToTrip(alert: alert));
  }

  void tapForegroundAlert() {
    if (isClosed) return;
    if (state case RiderNotificationForegroundAlert(:final alert)) {
      emit(RiderNotificationState.routeToTrip(alert: alert));
    }
  }

  void dismissAlert() {
    if (isClosed) return;
    emit(const RiderNotificationState.idle());
  }

  void consumeRoute() {
    if (isClosed) return;
    if (state is RiderNotificationRouteToTrip) {
      emit(const RiderNotificationState.idle());
    }
  }

  RiderRideAlert? _parseAlert(RemoteMessage message) {
    if (_expectedUid.isEmpty || _currentUid() != _expectedUid) return null;
    final data = message.data;
    final type = data['type']?.toString().trim();
    if (type != null && type.isNotEmpty && type != 'ride_status') {
      return null;
    }
    final rideId = data['rideId']?.toString().trim();
    if (rideId == null || !_validRideId.hasMatch(rideId)) return null;

    final status = data['status']?.toString().trim();
    final (defaultTitle, defaultBody) = _defaultsForStatus(status);
    final rawTitle =
        message.notification?.title ?? data['title']?.toString() ?? '';
    final rawBody =
        message.notification?.body ?? data['body']?.toString() ?? '';
    final title = rawTitle.trim().isNotEmpty ? rawTitle.trim() : defaultTitle;
    final body = rawBody.trim().isNotEmpty ? rawBody.trim() : defaultBody;

    return RiderRideAlert(
      rideId: rideId,
      title: title,
      body: body,
      status: status != null && status.isNotEmpty ? status : null,
      sequence: ++_sequence,
    );
  }

  (String, String) _defaultsForStatus(String? status) => switch (status) {
    'accepted' => (
      'Driver on the way',
      'Your driver is heading to your pickup.',
    ),
    'arrived' => (
      'Driver has arrived',
      'Your driver is waiting at your pickup location.',
    ),
    'in_progress' => ('Ride in progress', 'Your trip has started.'),
    'completed' => ('Ride completed', 'Thanks for riding with Ulendo.'),
    'cancelled' => ('Ride cancelled', 'Your ride has been cancelled.'),
    _ => ('Ride update', 'Tap to view your trip.'),
  };

  @override
  Future<void> close() async {
    if (_disposeService) {
      await _fcmService.dispose();
    }
    return super.close();
  }
}
