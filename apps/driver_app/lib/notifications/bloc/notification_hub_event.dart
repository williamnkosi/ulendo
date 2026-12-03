part of 'notification_hub_bloc.dart';

@freezed
sealed class NotificationHubEvent with _$NotificationHubEvent {
  const factory NotificationHubEvent.initialize({required String driverId}) =
      InitializeNotificationHubEvent;
  const factory NotificationHubEvent.received({
    required RemoteMessage message,
  }) = NotificationReceivedEvent;
  const factory NotificationHubEvent.disconnect() =
      DisconnectNotificationHubEvent;
  const factory NotificationHubEvent.status(DeviceRegistrationStatus status) =
      RegistrationStatusChanged;
}
