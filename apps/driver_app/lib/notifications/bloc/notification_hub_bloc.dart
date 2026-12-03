import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:ulendo_core/messaging/messaging.dart';
part 'notification_hub_event.dart';
part 'notification_hub_state.dart';
part 'notification_hub_bloc.freezed.dart';

/// Ready requires a current backend acknowledgement, never message receipt.
class NotificationHubBloc
    extends Bloc<NotificationHubEvent, NotificationHubState> {
  NotificationHubBloc({
    required FCMService fcmService,
    required this.registration,
    required this.currentUid,
  }) : _messages = fcmService,
       super(const FCMInitial()) {
    on<InitializeNotificationHubEvent>((event, emit) {
      _uid = event.driverId;
      if (_uid.isEmpty || currentUid() != _uid) {
        emit(const FCMInitial());
        return;
      }
      _listen();
      _streamFailed = false;
      registration.retry();
      _publish(
        _streamFailed
            ? DeviceRegistrationStatus.unavailable
            : registration.status,
        emit,
      );
    });
    on<RegistrationStatusChanged>((event, emit) {
      if (currentUid() != _uid) {
        emit(const FCMInitial());
        return;
      }
      _publish(
        _streamFailed
            ? DeviceRegistrationStatus.unavailable
            : registration.status,
        emit,
      );
    });
    on<NotificationReceivedEvent>((event, emit) {
      // Ride routing follows RTDB assignment, including push-free recovery.
      if (currentUid() != _uid) emit(const FCMInitial());
    });
    on<DisconnectNotificationHubEvent>((event, emit) async {
      _uid = '';
      await _subscription?.cancel();
      _subscription = null;
      await _messages.dispose();
      if (!isClosed) emit(const FCMInitial());
    });
  }
  final FCMService _messages;
  final DeviceRegistration registration;
  final String? Function() currentUid;
  StreamSubscription<DeviceRegistrationStatus>? _subscription;
  String _uid = '';
  bool _streamFailed = false;

  void _listen() {
    _subscription ??= registration.statuses.listen(
      (status) {
        _streamFailed = false;
        if (!isClosed) add(RegistrationStatusChanged(status));
      },
      onError: (Object _) {
        _streamFailed = true;
        if (!isClosed) {
          add(
            const RegistrationStatusChanged(
              DeviceRegistrationStatus.unavailable,
            ),
          );
        }
      },
    );
    void received(RemoteMessage message) {
      if (!isClosed && currentUid() == _uid) {
        add(NotificationReceivedEvent(message: message));
      }
    }

    _messages.setupForegroundMessageHandler(received);
    _messages.setupMessageOpenedHandler(received);
  }

  void _publish(
    DeviceRegistrationStatus status,
    Emitter<NotificationHubState> emit,
  ) {
    emit(switch (status) {
      DeviceRegistrationStatus.idle => const FCMInitial(),
      DeviceRegistrationStatus.registering => const FCMInitializing(),
      DeviceRegistrationStatus.registered => const FCMReady(),
      DeviceRegistrationStatus.unavailable => const FCMError(
        'Notifications unavailable. Enable notifications and retry.',
      ),
    });
  }

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    await _messages.dispose();
    return super.close();
  }
}
