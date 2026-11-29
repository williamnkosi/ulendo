enum DriverStatus {
  offline('offline'),
  available('available'),
  offered('offered'),
  busy('busy');

  const DriverStatus(this.wireValue);

  final String wireValue;

  static DriverStatus? fromWire(Object? value) {
    for (final status in values) {
      if (status.wireValue == value) return status;
    }
    return null;
  }
}
