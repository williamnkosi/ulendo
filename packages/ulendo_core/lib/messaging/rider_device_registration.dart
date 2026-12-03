import 'dart:async';
import 'dart:math';

import 'device_registration_repository.dart';
import 'device_token_service.dart';

enum DeviceRegistrationStatus { idle, registering, registered, unavailable }

class _Session {
  _Session(this.uid, this.id);
  final String uid;
  final String id;
  final Set<String> possibleTokens = {};
  String? registeredToken;
}

/// Installation lifecycle repository. All writes and invalidation share a queue.
/// A token enters possibleTokens BEFORE dispatch, including ambiguous failures.
class DeviceRegistration {
  DeviceRegistration({
    required this.tokens,
    required this.registrations,
    required this.currentUid,
    required this.authChanges,
    String Function()? newSessionId,
  }) : _newSessionId = newSessionId ?? _randomId;

  final DeviceTokenService tokens;
  final DeviceRegistrationRepository registrations;
  final String? Function() currentUid;
  final Stream<String?> authChanges;
  final String Function() _newSessionId;
  final _statuses = StreamController<DeviceRegistrationStatus>.broadcast();
  Stream<DeviceRegistrationStatus> get statuses => _statuses.stream;
  DeviceRegistrationStatus _statusValue = DeviceRegistrationStatus.idle;
  DeviceRegistrationStatus get status =>
      _session != null && currentUid() != _session!.uid
      ? DeviceRegistrationStatus.idle
      : _statusValue;
  StreamSubscription<String?>? _auth;
  StreamSubscription<String>? _refresh;
  Future<void> _queue = Future.value();
  _Session? _session;
  String? _observedUid;
  String? _latest;
  int _generation = 0;
  int _refreshVersion = 0;
  bool _started = false;
  bool _disposed = false;
  bool _needsInvalidation = false;
  bool _signingOut = false;

  static String _randomId() {
    final random = Random.secure();
    return List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  void _status(DeviceRegistrationStatus value) {
    if (_disposed) return;
    _statusValue = value;
    _statuses.add(value);
  }

  Future<void> _enqueue(Future<void> Function() work) {
    final result = _queue.then((_) => work());
    _queue = result.catchError((Object _, StackTrace _) {});
    return result;
  }

  /// Called only after restored credentials have been validated.
  void start() {
    if (_started || _disposed) return;
    _started = true;
    _auth = authChanges.listen(
      _changed,
      onError: (Object _) {
        _status(DeviceRegistrationStatus.unavailable);
      },
    );
    _changed(currentUid());
  }

  void _changed(String? uid) {
    if (_disposed || (uid == _observedUid && _session != null)) return;
    final hadSession = _session != null;
    _observedUid = uid;
    ++_generation;
    _latest = null;
    _status(DeviceRegistrationStatus.idle);
    unawaited(_refresh?.cancel());
    _refresh = null;
    if (hadSession) _needsInvalidation = true;
    _session = null;
    _signingOut = false;
    retry();
  }

  bool _valid(int generation, _Session session) =>
      !_disposed &&
      !_signingOut &&
      generation == _generation &&
      identical(session, _session) &&
      currentUid() == session.uid;

  void retry() {
    if (!_started || _disposed || _signingOut) return;
    final generation = _generation;
    unawaited(
      _enqueue(() async {
        if (_disposed || generation != _generation || _signingOut) return;
        if (_needsInvalidation) {
          await tokens.delete();
          _needsInvalidation = false;
        }
        final uid = currentUid();
        if (_disposed ||
            generation != _generation ||
            uid != _observedUid ||
            uid == null ||
            tokens.platform == null) {
          return;
        }
        final session = _session ??= _Session(uid, _newSessionId());
        _refresh ??= tokens.refreshes.listen(
          (token) {
            if (!_valid(generation, session)) return;
            if (_latest == token &&
                session.registeredToken == token &&
                session.possibleTokens.length == 1 &&
                status == DeviceRegistrationStatus.registered) {
              return;
            }
            ++_refreshVersion;
            _latest = token;
            _status(DeviceRegistrationStatus.registering);
            _scheduleToken(generation, session, token);
          },
          onError: (Object _) {
            if (!_valid(generation, session)) return;
            ++_refreshVersion;
            _latest = null;
            _status(DeviceRegistrationStatus.unavailable);
          },
        );
        final version = _refreshVersion;
        final token = await tokens.acquire();
        if (!_valid(generation, session)) return;
        if (version != _refreshVersion) return;
        _latest = token;
        if (token == null || token.trim().isEmpty) {
          _status(DeviceRegistrationStatus.unavailable);
          return;
        }
        _scheduleToken(generation, session, token);
      }).catchError((Object _, StackTrace _) {
        if (!_disposed && generation == _generation && !_signingOut) {
          _status(DeviceRegistrationStatus.unavailable);
        }
      }),
    );
  }

  void _scheduleToken(int generation, _Session session, String token) {
    unawaited(
      _enqueue(() async {
        if (!_valid(generation, session) ||
            _latest != token ||
            token.trim().isEmpty ||
            (session.registeredToken == token &&
                session.possibleTokens.length == 1 &&
                status == DeviceRegistrationStatus.registered)) {
          return;
        }
        _status(DeviceRegistrationStatus.registering);
        session.possibleTokens.add(token);
        final previous = session.registeredToken;
        await registrations.register(
          uid: session.uid,
          token: token,
          registrationId: session.id,
          platform: tokens.platform!,
          previousToken: previous,
        );
        // Retain every ambiguous older token until conditional deletion succeeds.
        session.registeredToken = token;
        if (!_valid(generation, session)) return;
        for (final old in session.possibleTokens.toList()) {
          if (!_valid(generation, session)) return;
          if (old == token) continue;
          await registrations.unregister(
            uid: session.uid,
            token: old,
            registrationId: session.id,
          );
          session.possibleTokens.remove(old);
        }
        if (_valid(generation, session) && _latest == token) {
          _status(DeviceRegistrationStatus.registered);
        }
      }).catchError((Object _, StackTrace _) {
        if (_valid(generation, session)) {
          _status(DeviceRegistrationStatus.unavailable);
        }
      }),
    );
  }

  Future<void> prepareForSignOut(String uid) {
    if (currentUid() != uid) {
      return Future.error(StateError('Account changed'));
    }
    ++_generation;
    _signingOut = true;
    _status(DeviceRegistrationStatus.idle);
    _latest = null;
    unawaited(_refresh?.cancel());
    _refresh = null;
    final session = _session;
    return _enqueue(() async {
      if (currentUid() != uid) throw StateError('Account changed');
      if (session != null) {
        for (final token in session.possibleTokens.toList()) {
          if (_disposed || currentUid() != uid) {
            throw StateError('Account changed during cleanup');
          }
          await registrations.unregister(
            uid: uid,
            token: token,
            registrationId: session.id,
          );
          session.possibleTokens.remove(token);
        }
        session.registeredToken = null;
      }
      if (_disposed || currentUid() != uid) {
        throw StateError('Account changed during cleanup');
      }
      try {
        await tokens.delete();
      } on DeviceTokenSetupUnavailable {
        // Every known/attempted registration has been removed above. A token
        // from an unclean account switch still requires native invalidation.
        if (_needsInvalidation) rethrow;
      }
      _needsInvalidation = false;
      _session = null;
    }).whenComplete(() {
      // If SDK signOut later fails, resume/permission retry can recover.
      _signingOut = false;
    });
  }

  Future<void> dispose() async {
    _disposed = true;
    ++_generation;
    await _auth?.cancel();
    await _refresh?.cancel();
    await _statuses.close();
  }
}

/// Backwards-compatible rider lifecycle name.
typedef RiderDeviceRegistration = DeviceRegistration;
