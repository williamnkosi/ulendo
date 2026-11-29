import 'dart:async';

import 'package:ulendo_models/models/active_trip.dart';
import 'package:ulendo_models/models/driver_status.dart';

import '../../services/ride_management_service.dart';

typedef DriverSession = ({
  DriverStatus availability,
  String? rideId,
  ActiveTrip? trip,
});

/// Joins availability and the current assignment, replacing listeners on
/// assignment changes and reconnect. It never interprets removal as completion.
class DriverSessionRepository {
  DriverSessionRepository(this.service);

  final RideManagementService service;

  Stream<DriverSession> watchSession() {
    late StreamController<DriverSession> output;
    StreamSubscription<bool>? connection;
    StreamSubscription<DriverAssignment>? driver;
    StreamSubscription<ActiveTrip?>? ride;
    var connectionVersion = 0;
    var assignmentVersion = 0;
    var closed = false;

    void fail(Object error, StackTrace stack) {
      if (!closed) output.addError(error, stack);
    }

    output = StreamController<DriverSession>(
      onListen: () {
        connection = service.watchConnection().distinct().listen((connected) {
          final version = ++connectionVersion;
          assignmentVersion++;
          unawaited(driver?.cancel());
          unawaited(ride?.cancel());
          driver = null;
          ride = null;
          if (!connected) {
            fail(
              StateError('Connection lost. Reconnecting to your trip…'),
              StackTrace.current,
            );
            return;
          }
          driver = service.watchDriver().listen(
            (assignment) {
              if (closed || version != connectionVersion) return;
              final token = ++assignmentVersion;
              unawaited(ride?.cancel());
              ride = null;
              final id = assignment.rideId;
              output.add((
                availability: assignment.status,
                rideId: id,
                trip: null,
              ));
              if (id == null) return;
              ride = service
                  .watchTrip(id)
                  .listen(
                    (trip) {
                      if (closed ||
                          version != connectionVersion ||
                          token != assignmentVersion) {
                        return;
                      }
                      if (trip == null) {
                        fail(
                          StateError(
                            'The assigned trip is unavailable. Retry synchronization.',
                          ),
                          StackTrace.current,
                        );
                        return;
                      }
                      output.add((
                        availability: assignment.status,
                        rideId: id,
                        trip: trip,
                      ));
                    },
                    onError: (Object error, StackTrace stack) {
                      if (version == connectionVersion &&
                          token == assignmentVersion) {
                        fail(error, stack);
                      }
                    },
                  );
            },
            onError: (Object error, StackTrace stack) {
              if (version == connectionVersion) {
                assignmentVersion++;
                unawaited(ride?.cancel());
                ride = null;
                fail(error, stack);
              }
            },
          );
        }, onError: fail);
      },
      onCancel: () async {
        closed = true;
        connectionVersion++;
        assignmentVersion++;
        await connection?.cancel();
        await driver?.cancel();
        await ride?.cancel();
      },
    );
    // Repeat an unchanged session after reconnect to clear connection errors.
    return output.stream;
  }

  Future<ActiveTrip?> getEndedTrip(String rideId) =>
      service.getEndedTrip(rideId);

  Future<ActiveTrip?> getCompletedTrip(String rideId) =>
      service.getCompletedTrip(rideId);
}
