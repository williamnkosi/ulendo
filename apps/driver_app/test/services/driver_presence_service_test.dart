import 'dart:async';

import 'package:driver_app/services/driver_presence_service.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockDatabase extends Mock implements FirebaseDatabase {}

class MockReference extends Mock implements DatabaseReference {}

class MockDisconnect extends Mock implements OnDisconnect {}

class MockEvent extends Mock implements DatabaseEvent {}

class MockSnapshot extends Mock implements DataSnapshot {}

DatabaseEvent connected(bool value) {
  final event = MockEvent();
  final snapshot = MockSnapshot();
  when(() => snapshot.value).thenReturn(value);
  when(() => event.snapshot).thenReturn(snapshot);
  return event;
}

Future<void> waitFor(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline))
      throw StateError('Heartbeat was not published');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

void main() {
  late DriverPresenceService service;
  late MockReference presence;
  late MockDisconnect disconnect;
  late StreamController<DatabaseEvent> connection;
  late List<Map<String, Object?>> writes;

  setUp(() {
    final db = MockDatabase();
    presence = MockReference();
    disconnect = MockDisconnect();
    final info = MockReference();
    final connections = MockReference();
    final session = MockReference();
    connection = StreamController<DatabaseEvent>.broadcast();
    writes = [];
    var id = 0;
    when(() => db.ref('driver_presence/driver')).thenReturn(presence);
    when(() => db.ref('.info/connected')).thenReturn(info);
    when(() => info.onValue).thenAnswer((_) => connection.stream);
    when(() => presence.child('connections')).thenReturn(connections);
    when(() => connections.push()).thenAnswer((_) {
      id++;
      when(() => session.key).thenReturn('session-$id');
      return session;
    });
    when(() => presence.onDisconnect()).thenReturn(disconnect);
    when(() => disconnect.update(any())).thenAnswer((_) async {});
    when(() => presence.update(any())).thenAnswer((invocation) async {
      writes.add(
        Map<String, Object?>.from(invocation.positionalArguments.single as Map),
      );
    });
    service = DriverPresenceService(
      database: db,
      driverId: 'driver',
      heartbeatInterval: const Duration(milliseconds: 20),
    );
  });

  tearDown(() async {
    await service.dispose();
    expect(connection.hasListener, isFalse);
    await connection.close();
  });

  test(
    'arms disconnect before publishing and sends server heartbeats without GPS',
    () async {
      final armed = Completer<void>();
      when(() => disconnect.update(any())).thenAnswer((_) => armed.future);
      final start = service.start();
      connection.add(connected(true));
      await Future<void>.delayed(Duration.zero);
      expect(writes, isEmpty);
      armed.complete();
      await Future<void>.delayed(Duration.zero);
      await start;
      verify(
        () => disconnect.update({
          'connections/session-1': null,
          'lastSeenAt': ServerValue.timestamp,
        }),
      ).called(1);
      expect(writes.single, {
        'connections/session-1': {
          'connectedAt': ServerValue.timestamp,
          'heartbeatAt': ServerValue.timestamp,
        },
        'lastSeenAt': ServerValue.timestamp,
      });
      await waitFor(
        () => writes.any(
          (write) => write.containsKey('connections/session-1/heartbeatAt'),
        ),
      );
      expect(writes.last, {
        'connections/session-1/heartbeatAt': ServerValue.timestamp,
        'lastSeenAt': ServerValue.timestamp,
      });
      await service.dispose();
    },
  );

  test(
    'disconnect stops heartbeat and reconnect gets a new connection ID',
    () async {
      final start = service.start();
      connection.add(connected(true));
      await Future<void>.delayed(Duration.zero);
      await start;
      connection.add(connected(false));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(writes, hasLength(1));
      connection.add(connected(true));
      await Future<void>.delayed(Duration.zero);
      expect(writes.last.containsKey('connections/session-2'), isTrue);
      await service.dispose();
      expect(writes.last, {
        'connections/session-2': null,
        'lastSeenAt': ServerValue.timestamp,
      });
    },
  );

  test(
    'closing during registration cannot advertise a live connection',
    () async {
      final armed = Completer<void>();
      when(() => disconnect.update(any())).thenAnswer((_) => armed.future);
      final start = service.start();
      final assertion = expectLater(start, throwsStateError);
      connection.add(connected(true));
      await Future<void>.delayed(Duration.zero);
      await service.dispose();
      armed.complete();
      await Future<void>.delayed(Duration.zero);
      await assertion;
      expect(writes, isEmpty);
    },
  );

  test('registration failure is surfaced and can be retried', () async {
    when(() => disconnect.update(any())).thenThrow(StateError('Denied'));
    final start = service.start();
    final assertion = expectLater(start, throwsStateError);
    connection.add(connected(true));
    await Future<void>.delayed(Duration.zero);
    await assertion;
    expect(writes, isEmpty);
    when(() => disconnect.update(any())).thenAnswer((_) async {});
    final retry = service.start();
    await Future<void>.delayed(Duration.zero);
    await retry;
    expect(writes, hasLength(1));
    await service.dispose();
  });
}
