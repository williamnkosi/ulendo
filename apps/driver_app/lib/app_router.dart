import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'account/driver_registration_page.dart';
import 'login_page.dart';
import 'welcome_page.dart';

class DriverAppRouter {
  DriverAppRouter() {
    _refreshListenable = _StreamRefreshListenable(
      FirebaseAuth.instance.authStateChanges(),
    );
  }

  late final _StreamRefreshListenable _refreshListenable;

  late final GoRouter router = GoRouter(
    initialLocation: '/home',
    refreshListenable: _refreshListenable,
    redirect: (_, state) {
      final isSignedIn = FirebaseAuth.instance.currentUser != null;
      final isOnAuthPage = const {
        '/welcome',
        '/sign-in',
        '/sign-up',
      }.contains(state.matchedLocation);

      if (!isSignedIn && !isOnAuthPage) {
        return '/welcome';
      }

      if (isSignedIn && isOnAuthPage) {
        return '/home';
      }

      return null;
    },
    routes: [
      GoRoute(path: '/welcome', builder: (_, __) => const DriverWelcomePage()),
      GoRoute(
        path: '/sign-up',
        builder: (_, __) => const DriverLoginPage(isSignUp: true),
      ),
      GoRoute(path: '/sign-in', builder: (_, __) => const DriverLoginPage()),
      GoRoute(path: '/home', builder: (_, _) => const DriverRegistrationGate()),
    ],
  );

  void dispose() {
    _refreshListenable.dispose();
  }
}

class _StreamRefreshListenable extends ChangeNotifier {
  _StreamRefreshListenable(Stream<dynamic> stream) {
    _subscription = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<dynamic> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
