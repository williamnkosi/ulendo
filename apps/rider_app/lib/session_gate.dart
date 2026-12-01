import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:ulendo_core/auth/auth_repository.dart';

/// Validate a restored session before mounting account-specific screens.
class RiderSessionGate extends StatefulWidget {
  const RiderSessionGate({
    super.key,
    required this.child,
    this.auth,
    this.authRepository,
    this.onValidated,
  });

  final Widget child;
  final FirebaseAuth? auth;
  final AuthRepository? authRepository;
  final VoidCallback? onValidated;

  @override
  State<RiderSessionGate> createState() => _RiderSessionGateState();
}

class _RiderSessionGateState extends State<RiderSessionGate> {
  late final FirebaseAuth _auth;
  bool _busy = true;
  bool _ready = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _auth = widget.auth ?? FirebaseAuth.instance;
    _validate();
  }

  Future<void> _validate() async {
    final attempt = ++_attempt;
    setState(() => _busy = true);
    try {
      final user = _auth.currentUser;
      if (user != null) {
        try {
          await user.reload().timeout(const Duration(seconds: 10));
        } on FirebaseAuthException catch (error) {
          if (!const {
            'user-disabled',
            'user-not-found',
            'user-token-expired',
            'invalid-user-token',
          }.contains(error.code)) {
            rethrow;
          }
          if (_auth.currentUser?.uid == user.uid) {
            // Registration has not started, so the shared hook only invalidates
            // the local token; it needs no authenticated backend operation.
            await (widget.authRepository?.signOut() ?? _auth.signOut()).timeout(
              const Duration(seconds: 10),
            );
          }
        }
      }
      if (mounted && attempt == _attempt) {
        widget.onValidated?.call();
        setState(() => _ready = true);
      }
    } catch (_) {
      // Keep protected screens unmounted until validation or sign-out succeeds.
    } finally {
      if (mounted && attempt == _attempt) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    final attempt = ++_attempt;
    setState(() => _busy = true);
    try {
      await (widget.authRepository?.signOut() ?? _auth.signOut()).timeout(
        const Duration(seconds: 10),
      );
      if (mounted && attempt == _attempt) {
        widget.onValidated?.call();
        setState(() => _ready = true);
      }
    } catch (_) {
      // Both recovery actions remain available after a failed sign-out.
    } finally {
      if (mounted && attempt == _attempt) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.child;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _busy
                ? const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('Checking your session...'),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Unable to verify your session. Check your connection and retry, or sign out to use another account.',
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _validate,
                        child: const Text('Retry'),
                      ),
                      TextButton(
                        onPressed: _signOut,
                        child: const Text('Sign out'),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
