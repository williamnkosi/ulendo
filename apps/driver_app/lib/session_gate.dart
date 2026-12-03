import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'services/driver_session_validation_repository.dart';
import 'session/driver_session_cubit.dart';

class DriverSessionGate extends StatelessWidget {
  const DriverSessionGate({
    super.key,
    required this.repository,
    required this.onValidated,
    required this.child,
  });
  final DriverSessionValidationRepository repository;
  final VoidCallback onValidated;
  final Widget child;
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => DriverSessionCubit(repository)..validate(),
    child: BlocConsumer<DriverSessionCubit, DriverSessionState>(
      listener: (_, state) {
        if (state is DriverSessionReady) onValidated();
      },
      builder: (context, state) => switch (state) {
        DriverSessionReady() => child,
        DriverSessionChecking() => const Scaffold(
          body: SafeArea(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(
                    semanticsLabel: 'Checking your session',
                  ),
                  SizedBox(height: 16),
                  Text('Checking your session…'),
                ],
              ),
            ),
          ),
        ),
        DriverSessionFailure() => Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Unable to verify your session. Check your connection and retry, or sign out to use another account.',
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: context.read<DriverSessionCubit>().validate,
                      child: const Text('Retry'),
                    ),
                    TextButton(
                      onPressed: context.read<DriverSessionCubit>().signOut,
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      },
    ),
  );
}
