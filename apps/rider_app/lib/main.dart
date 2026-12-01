import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_ui/ulendo_ui.dart';

import 'app_router.dart';
import 'firebase_options.dart';
import 'session_gate.dart';

/// Handle notifications when app is in background or terminated
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  print('Handling a background message: ${message.messageId}');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  runZonedGuarded(
    () async {
      await dotenv.load(fileName: ".env");
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );

      // Setup background message handler before running the app
      FirebaseMessaging.onBackgroundMessage(
        _firebaseMessagingBackgroundHandler,
      );

      runApp(const MyApp());
    },
    (error, stackTrace) {
      print('=== UNCAUGHT EXCEPTION ===');
      print('$error');
      print('STACK TRACE:\n$stackTrace');
    },
  );
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late final RiderAppRouter _appRouter;
  late final RiderDeviceRegistration _registration;
  late final AuthRepository _authRepository;

  @override
  void initState() {
    super.initState();
    _appRouter = RiderAppRouter();
    final auth = FirebaseAuth.instance;
    _registration = RiderDeviceRegistration(
      tokens: FirebaseDeviceTokenService(),
      registrations: FirebaseDeviceRegistrationRepository(),
      currentUid: () => auth.currentUser?.uid,
      authChanges: auth.authStateChanges().map((user) => user?.uid),
    );
    _authRepository = AuthRepository(
      firebaseAuth: auth,
      beforeSignOut: _registration.prepareForSignOut,
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _registration.retry();
  }

  @override
  void dispose() {
    _appRouter.dispose();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_registration.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<AuthRepository>.value(value: _authRepository),
        RepositoryProvider<RiderDeviceRegistration>.value(value: _registration),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>(
            create: (_) =>
                AuthBloc(authRepository: _authRepository)
                  ..add(const AuthStarted()),
          ),
        ],
        child: MaterialApp.router(
          theme: buildAppTheme(),
          routerConfig: _appRouter.router,
          builder: (context, child) => RiderSessionGate(
            authRepository: _authRepository,
            onValidated: _registration.start,
            child: child!,
          ),
        ),
      ),
    );
  }
}
