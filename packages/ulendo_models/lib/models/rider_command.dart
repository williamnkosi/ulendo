/// Callable operations available to the rider in the happy-path milestone.
enum RiderCommand {
  requestRide('requestRideFunction');

  const RiderCommand(this.functionName);

  final String functionName;
}
