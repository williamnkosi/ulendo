import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'login_page.dart';
import 'welcome_page.dart';
import 'rider_shell/rider_shell.dart';

class RiderAppRouter {
  RiderAppRouter({FirebaseAuth? auth, this.homeBuilder}) {
    _session = _RiderAuthSession(auth ?? FirebaseAuth.instance);
  }

  final Widget Function(BuildContext, User)? homeBuilder;
  late final _RiderAuthSession _session;

  late final GoRouter router = GoRouter(
    initialLocation: '/home',
    refreshListenable: _session,
    redirect: (_, state) {
      final isSignedIn = _session.user != null;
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
      GoRoute(path: '/welcome', builder: (_, _) => const RiderWelcomePage()),
      GoRoute(
        path: '/sign-up',
        builder: (_, _) => const RiderLoginPage(isSignUp: true),
      ),
      GoRoute(path: '/sign-in', builder: (_, _) => const RiderLoginPage()),
      GoRoute(
        path: '/home',
        pageBuilder: (context, state) {
          final generation = _session.generation;
          return MaterialPage<void>(
            // Replacing this page also removes imperative ride/draft routes.
            key: ValueKey('rider-session-$generation'),
            child: ListenableBuilder(
              listenable: _session,
              builder: (context, _) {
                final user = _session.user;
                if (user == null || generation != _session.generation) {
                  return const SizedBox.shrink();
                }
                return homeBuilder?.call(context, user) ??
                    RiderShell(userId: user.uid, email: user.email);
              },
            ),
          );
        },
      ),
    ],
  );

  void dispose() {
    router.dispose();
    _session.dispose();
  }
}

class _RiderAuthSession extends ChangeNotifier {
  _RiderAuthSession(FirebaseAuth auth) : user = auth.currentUser {
    _subscription = auth.authStateChanges().listen((next) {
      if (user?.uid != next?.uid) generation++;
      user = next;
      notifyListeners();
    });
  }

  User? user;
  int generation = 0;
  late final StreamSubscription<User?> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
