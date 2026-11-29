import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

/// Connection health is independent of the driver's availability and GPS.
/// Each reconnect gets its own ID so old disconnect hooks cannot remove a new
/// connection (including connections from another device).
class DriverPresenceService {
  DriverPresenceService({
    FirebaseDatabase? database,
    String? driverId,
    Duration heartbeatInterval = const Duration(seconds: 15),
  }) : _database = database,
       _driverId = driverId,
       _heartbeatInterval = heartbeatInterval;

  final FirebaseDatabase? _database;
  final String? _driverId;
  final Duration _heartbeatInterval;
  DatabaseReference? _presence;
  StreamSubscription<bool>? _connection;
  Timer? _heartbeat;
  Completer<void>? _ready;
  Future<void>? _registration;
  String? _connectionId;
  bool _connected = false;
  bool _disposed = false;
  bool _writingHeartbeat = false;
  int _generation = 0;

  Future<void> start() async {
    if (_disposed) throw StateError('Presence service is closed');
    if (_connected && _connectionId != null) return;
    if (_ready == null || _ready!.isCompleted) _ready = Completer<void>();
    final ready = _ready!;
    if (_connection == null) {
      final uid = _driverId ?? FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) {
        throw StateError('Driver not authenticated');
      }
      final db = _database ?? FirebaseDatabase.instance;
      _presence = db.ref('driver_presence/$uid');
      _connection = db
          .ref('.info/connected')
          .onValue
          .map((event) => event.snapshot.value == true)
          .distinct()
          .listen(
            (connected) {
              _generation++;
              _connected = connected;
              _heartbeat?.cancel();
              _connectionId = null;
              if (_connected) _beginRegistration();
            },
            onError: (Object error, StackTrace stack) {
              _connected = false;
              _generation++;
              _heartbeat?.cancel();
              _connectionId = null;
              if (!(_ready?.isCompleted ?? true)) _ready!.complete();
            },
          );
    } else if (_connected) {
      _beginRegistration();
    }
    await ready.future.timeout(const Duration(seconds: 15));
    if (_connectionId == null) {
      throw StateError('Unable to publish driver presence');
    }
  }

  void _beginRegistration() {
    if (_registration != null || _disposed) return;
    final generation = _generation;
    _registration = _register(generation)
        .catchError((Object error) {
          // Completion below makes failed registration retryable only after
          // its in-flight marker has been cleared.
        })
        .whenComplete(() {
          _registration = null;
          if (!_disposed && _connected && generation != _generation) {
            _beginRegistration();
          } else if (!_disposed &&
              generation == _generation &&
              _connectionId == null &&
              !(_ready?.isCompleted ?? true)) {
            _ready!.complete();
          }
        });
  }

  Future<void> _register(int generation) async {
    final presence = _presence!;
    final id = presence.child('connections').push().key!;
    // Arm server cleanup BEFORE advertising a connection. The timestamp is
    // evaluated by Firebase when the socket actually disconnects.
    await presence.onDisconnect().update({
      'connections/$id': null,
      'lastSeenAt': ServerValue.timestamp,
    });
    if (_disposed || !_connected || generation != _generation) return;
    await presence.update({
      'connections/$id': {
        'connectedAt': ServerValue.timestamp,
        'heartbeatAt': ServerValue.timestamp,
      },
      'lastSeenAt': ServerValue.timestamp,
    });
    if (_disposed || !_connected || generation != _generation) {
      if (_connected) await _remove(id);
      return;
    }
    _connectionId = id;
    if (!(_ready?.isCompleted ?? true)) _ready!.complete();
    _heartbeat = Timer.periodic(_heartbeatInterval, (_) {
      unawaited(_beat(id, generation));
    });
  }

  Future<void> _beat(String id, int generation) async {
    if (_writingHeartbeat ||
        _disposed ||
        !_connected ||
        generation != _generation) {
      return;
    }
    _writingHeartbeat = true;
    try {
      // A heartbeat cannot recreate a removed connection: the rules require
      // its immutable connectedAt field to already exist.
      await _presence!.update({
        'connections/$id/heartbeatAt': ServerValue.timestamp,
        'lastSeenAt': ServerValue.timestamp,
      });
    } catch (_) {
      // Failed heartbeats expire server-side; never pretend they succeeded.
    } finally {
      _writingHeartbeat = false;
    }
  }

  Future<void> _remove(String id) => _presence!.update({
    'connections/$id': null,
    'lastSeenAt': ServerValue.timestamp,
  });

  Future<void> dispose() async {
    _disposed = true;
    _generation++;
    _heartbeat?.cancel();
    if (!(_ready?.isCompleted ?? true)) _ready!.complete();
    await _connection?.cancel();
    final id = _connectionId;
    _connectionId = null;
    if (_connected && id != null) {
      try {
        await _remove(id).timeout(const Duration(seconds: 5));
      } catch (_) {
        // onDisconnect and heartbeat expiry cover abrupt/auth-loss cleanup.
      }
    }
  }
}
