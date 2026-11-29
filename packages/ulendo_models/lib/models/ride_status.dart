/// Status values shared with the Firebase ride contract.
enum RideStatus {
  requested('requested'),
  offered('offered'),
  accepted('accepted'),
  arrived('arrived'),
  inProgress('in_progress'),
  completed('completed'),
  cancelled('cancelled'),
  expired('expired'),
  declined('declined');

  const RideStatus(this.wireValue);

  final String wireValue;

  bool get canCancel =>
      this == requested ||
      this == offered ||
      this == accepted ||
      this == arrived;

  /// Unknown backend values must not be interpreted as a successful transition.
  static RideStatus? fromWire(Object? value) {
    for (final status in values) {
      if (status.wireValue == value) return status;
    }
    return null;
  }
}
