import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ulendo_core/messaging/messaging.dart';

class Tokens implements DeviceTokenService {
  final events = StreamController<String>.broadcast(sync: true);
  Future<String?> Function() get = () async => 'one';
  Future<void> Function() invalidate = () async {};
  int deletions = 0;
  int acquisitions = 0;
  @override
  String? platform = 'android';
  @override
  Stream<String> get refreshes => events.stream;
  @override
  Future<String?> acquire() {
    acquisitions++;
    return get();
  }

  @override
  Future<void> delete() async {
    deletions++;
    await invalidate();
  }
}

class Registrations implements DeviceRegistrationRepository {
  final writes = <String>[];
  final records = <String, String>{'other-device': 'A'};
  final removals = <String>[];
  Future<void> Function()? afterWrite;
  Future<void> Function()? beforeRemove;
  @override
  Future<void> register({
    required String uid,
    required String token,
    required String registrationId,
    required String platform,
    String? previousToken,
  }) async {
    writes.add('$uid:$token');
    records[token] = uid;
    if (previousToken != null) records.remove(previousToken);
    await afterWrite?.call();
  }

  @override
  Future<void> unregister({
    required String uid,
    required String token,
    required String registrationId,
  }) async {
    await beforeRemove?.call();
    removals.add('$uid:$token');
    if (records[token] == uid) records.remove(token);
  }
}

Future<void> settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late Tokens tokens;
  late Registrations api;
  late StreamController<String?> auth;
  late RiderDeviceRegistration registration;
  String? uid;
  setUp(() {
    uid = 'A';
    tokens = Tokens();
    api = Registrations();
    auth = StreamController<String?>.broadcast(sync: true);
    registration = RiderDeviceRegistration(
      tokens: tokens,
      registrations: api,
      currentUid: () => uid,
      authChanges: auth.stream,
      newSessionId: () => 'a' * 64,
    );
  });
  tearDown(() async {
    await registration.dispose();
    await tokens.events.close();
    await auth.close();
  });
  test('validated startup and repeated start register once', () async {
    registration.start();
    registration.start();
    auth.add('A');
    await settle();
    registration.retry();
    await settle();
    expect(api.writes, ['A:one']);
    expect(registration.status, DeviceRegistrationStatus.registered);
    expect(tokens.events.hasListener, true);
  });
  test(
    'revoked consent clears ready and restored consent registers again',
    () async {
      registration.start();
      await settle();
      expect(registration.status, DeviceRegistrationStatus.registered);
      tokens.get = () async => null;
      registration.retry();
      await settle();
      expect(registration.status, DeviceRegistrationStatus.unavailable);
      expect(api.writes, ['A:one']);
      tokens.get = () async => 'one';
      registration.retry();
      await settle();
      expect(registration.status, DeviceRegistrationStatus.registered);
      expect(api.writes, ['A:one', 'A:one']);
      expect(api.removals, isEmpty);
    },
  );
  test(
    'optional setup cannot strand session after conditional cleanup',
    () async {
      registration.start();
      await settle();
      tokens.invalidate = () async => throw DeviceTokenSetupUnavailable();
      await registration.prepareForSignOut('A');
      expect(api.records, {'other-device': 'A'});
      expect(api.removals, ['A:one']);
    },
  );
  test(
    'optional setup does not bypass unresolved registration cleanup',
    () async {
      registration.start();
      await settle();
      tokens.invalidate = () async => throw DeviceTokenSetupUnavailable();
      api.beforeRemove = () async => throw StateError('offline');
      await expectLater(registration.prepareForSignOut('A'), throwsStateError);
      expect(api.records['one'], 'A');
      expect(tokens.deletions, 0);
    },
  );
  test(
    'refresh stream failure invalidates ready until retry acknowledgement',
    () async {
      registration.start();
      await settle();
      tokens.events.addError(StateError('permission revoked'));
      await settle();
      expect(registration.status, DeviceRegistrationStatus.unavailable);
      registration.retry();
      await settle();
      expect(registration.status, DeviceRegistrationStatus.registered);
    },
  );
  test('unauthenticated startup waits for later sign in', () async {
    uid = null;
    registration.start();
    await settle();
    expect(api.writes, isEmpty);
    uid = 'B';
    auth.add(uid);
    await settle();
    expect(api.writes, ['B:one']);
  });
  test('refresh during getToken wins over old acquisition', () async {
    final pending = Completer<String?>();
    tokens.get = () => pending.future;
    registration.start();
    await settle();
    tokens.events.add('two');
    tokens.events.add('three');
    pending.complete('one');
    await settle();
    expect(api.writes, ['A:three']);
  });
  test('refresh while write pending leaves newest token only', () async {
    final pending = Completer<void>();
    api.afterWrite = () => pending.future;
    registration.start();
    await settle();
    tokens.events.add('two');
    tokens.events.add('three');
    api.afterWrite = null;
    pending.complete();
    await settle();
    expect(api.writes, ['A:one', 'A:three']);
    expect(api.records, {'other-device': 'A', 'three': 'A'});
  });
  test('ambiguous committed error is retained for sign out', () async {
    api.afterWrite = () async => throw StateError('transport');
    registration.start();
    await settle();
    expect(registration.status, DeviceRegistrationStatus.unavailable);
    await registration.prepareForSignOut('A');
    expect(api.records, {'other-device': 'A'});
    expect(tokens.deletions, 1);
  });
  test('failed cleanup keeps credentials and can retry', () async {
    registration.start();
    await settle();
    api.beforeRemove = () async => throw StateError('offline');
    await expectLater(registration.prepareForSignOut('A'), throwsStateError);
    expect(uid, 'A');
    expect(tokens.deletions, 0);
    api.beforeRemove = null;
    await registration.prepareForSignOut('A');
    expect(api.records, {'other-device': 'A'});
  });
  test('failed deletion is retryable before sign out', () async {
    registration.start();
    await settle();
    tokens.invalidate = () async => throw StateError('offline');
    await expectLater(registration.prepareForSignOut('A'), throwsStateError);
    tokens.invalidate = () async {};
    await registration.prepareForSignOut('A');
    expect(tokens.deletions, 2);
  });
  test(
    'account switch during getToken invalidates before B acquisition',
    () async {
      final pending = Completer<String?>();
      tokens.get = () => pending.future;
      registration.start();
      await settle();
      uid = 'B';
      auth.add(uid);
      tokens.get = () async {
        expect(tokens.deletions, 1);
        return 'new';
      };
      pending.complete('old');
      await settle();
      expect(api.writes, ['B:new']);
    },
  );
  test('ambiguous A write drains then invalidates before B starts', () async {
    final pending = Completer<void>();
    api.afterWrite = () => pending.future;
    registration.start();
    await settle();
    uid = null;
    auth.add(null);
    uid = 'B';
    auth.add(uid);
    tokens.get = () async {
      expect(tokens.deletions, 1);
      return 'new';
    };
    api.afterWrite = null;
    pending.completeError(StateError('lost acknowledgement'));
    await settle();
    expect(api.writes, ['A:one', 'B:new']);
    expect(tokens.deletions, 1);
  });
  test('failed transition invalidation blocks B until retry', () async {
    registration.start();
    await settle();
    tokens.invalidate = () async => throw StateError('offline');
    uid = 'B';
    auth.add(uid);
    await settle();
    expect(api.writes, ['A:one']);
    expect(registration.status, DeviceRegistrationStatus.unavailable);
    tokens.invalidate = () async {};
    tokens.get = () async => 'new';
    registration.retry();
    await settle();
    expect(api.writes, ['A:one', 'B:new']);
  });
  test(
    'A to null to B to C while invalidation waits acquires only C',
    () async {
      registration.start();
      await settle();
      final deletion = Completer<void>();
      tokens.invalidate = () => deletion.future;
      uid = null;
      auth.add(null);
      await settle();
      uid = 'B';
      auth.add(uid);
      uid = 'C';
      auth.add(uid);
      tokens.get = () async => 'fresh';
      expect(api.writes, ['A:one']);
      deletion.complete();
      await settle();
      expect(api.writes, ['A:one', 'C:fresh']);
      expect(tokens.deletions, 1);
    },
  );
  test(
    'successful refresh removes every ambiguously committed token',
    () async {
      api.afterWrite = () async => throw StateError('lost acknowledgement');
      registration.start();
      await settle();
      tokens.events.add('two');
      await settle();
      api.afterWrite = null;
      tokens.events.add('three');
      await settle();
      expect(api.records, {'other-device': 'A', 'three': 'A'});
      expect(api.removals, ['A:one', 'A:two']);
      expect(registration.status, DeviceRegistrationStatus.registered);
    },
  );
  test('sign out during acquisition suppresses the acquired token', () async {
    final pending = Completer<String?>();
    tokens.get = () => pending.future;
    registration.start();
    await settle();
    final cleanup = registration.prepareForSignOut('A');
    tokens.events.add('late-refresh');
    pending.complete('late-acquisition');
    await cleanup;
    await settle();
    expect(api.writes, isEmpty);
    expect(tokens.deletions, 1);
  });
  test('null token and acquisition and stream errors recover', () async {
    tokens.get = () async => null;
    registration.start();
    await settle();
    expect(registration.status, DeviceRegistrationStatus.unavailable);
    tokens.events.addError(StateError('stream'));
    await settle();
    tokens.get = () async => throw StateError('token');
    registration.retry();
    await settle();
    tokens.get = () async => 'one';
    registration.retry();
    await settle();
    expect(api.writes, ['A:one']);
  });
  test('account switch during cleanup blocks late local deletion', () async {
    registration.start();
    await settle();
    final pending = Completer<void>();
    api.beforeRemove = () => pending.future;
    final cleanup = registration.prepareForSignOut('A');
    final failed = expectLater(cleanup, throwsStateError);
    await settle();
    uid = 'B';
    auth.add(uid);
    tokens.get = () async => 'new';
    api.beforeRemove = null;
    pending.complete();
    await failed;
    await settle();
    expect(api.writes, ['A:one', 'B:new']);
    expect(tokens.deletions, 1);
  });
  test(
    'dispose during registration prevents follow-up cleanup calls',
    () async {
      registration.start();
      await settle();
      final pending = Completer<void>();
      api.afterWrite = () => pending.future;
      tokens.events.add('two');
      await settle();
      await registration.dispose();
      pending.complete();
      await settle();
      expect(api.removals, isEmpty);
    },
  );
  test(
    'failed SDK sign out can recover registration for the current user',
    () async {
      registration.start();
      await settle();
      await registration.prepareForSignOut('A');
      tokens.get = () async => 'new';
      registration.retry();
      await settle();
      expect(api.writes, ['A:one', 'A:new']);
    },
  );
  test(
    'cleanup before start invalidates locally without backend auth',
    () async {
      await registration.prepareForSignOut('A');
      expect(tokens.deletions, 1);
      expect(api.removals, isEmpty);
      expect(api.writes, isEmpty);
    },
  );
  test(
    'dispose cancels subscriptions and suppresses pending acquisition',
    () async {
      final pending = Completer<String?>();
      tokens.get = () => pending.future;
      registration.start();
      await settle();
      await registration.dispose();
      pending.complete('old');
      await settle();
      expect(api.writes, isEmpty);
      expect(tokens.events.hasListener, false);
    },
  );
}
