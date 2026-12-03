part of 'notification_hub_bloc.dart';

@freezed
sealed class NotificationHubState with _$NotificationHubState {
  const factory NotificationHubState.initial() = FCMInitial;
  const factory NotificationHubState.initializing() = FCMInitializing;
  const factory NotificationHubState.ready() = FCMReady;
  const factory NotificationHubState.failure(String message) = FCMError;
}
