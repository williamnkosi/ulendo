import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/ulendo_core.dart';

import '../driver_shell/driver_shell.dart';
import 'driver_registration_cubit.dart';
import 'driver_registration_repository.dart';
import 'driver_permission_setup.dart';

class DriverRegistrationGate extends StatelessWidget {
  const DriverRegistrationGate({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    key: ValueKey(FirebaseAuth.instance.currentUser?.uid),
    create: (_) =>
        DriverRegistrationCubit(DriverRegistrationRepository())..load(),
    child: const DriverRegistrationPage(),
  );
}

class DriverRegistrationPage extends StatelessWidget {
  const DriverRegistrationPage({super.key});

  @override
  Widget build(BuildContext context) => BlocListener<AuthBloc, AuthState>(
    listener: (context, state) {
      if (state is AuthFailure) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(state.errorMessage)));
      }
    },
    child: BlocBuilder<DriverRegistrationCubit, DriverRegistrationState>(
      builder: (context, state) => switch (state) {
        RegistrationReady(:final recoveringRide, :final enrolled) =>
          BlocProvider(
            create: (_) =>
                PermissionsBloc()..add(const CheckDriverPermissionsEvent()),
            child: DriverPermissionSetup(
              recoveringRide: recoveringRide,
              child: DriverShell(enrolled: enrolled),
            ),
          ),
        RegistrationConfirmed() => Scaffold(
          appBar: AppBar(
            title: const Text('Registration complete'),
            actions: const [_SignOut()],
          ),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.check_circle_outline,
                    size: 64,
                    color: Colors.green,
                  ),
                  const SizedBox(height: 16),
                  const Text('Your driver account is ready.'),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: () => context
                        .read<DriverRegistrationCubit>()
                        .continueToHome(),
                    child: const Text('Continue to Home'),
                  ),
                ],
              ),
            ),
          ),
        ),
        RegistrationLoading() => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
        RegistrationLoadFailure() => Scaffold(
          appBar: AppBar(
            title: const Text('Driver setup'),
            actions: const [_SignOut()],
          ),
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Unable to load your registration. Check your connection.',
                ),
                ElevatedButton(
                  onPressed: () =>
                      context.read<DriverRegistrationCubit>().load(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        RegistrationEditing() ||
        RegistrationFailure() ||
        RegistrationSubmitting() => _RegistrationForm(state: state),
      },
    ),
  );
}

class _SignOut extends StatefulWidget {
  const _SignOut();
  @override
  State<_SignOut> createState() => _SignOutState();
}

class _SignOutState extends State<_SignOut> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) => BlocListener<AuthBloc, AuthState>(
    listener: (_, state) {
      if (state is AuthFailure) setState(() => _busy = false);
    },
    child: TextButton(
      onPressed: _busy
          ? null
          : () {
              setState(() => _busy = true);
              context.read<AuthBloc>().add(const SignOutRequested());
            },
      child: Text(_busy ? 'Signing out…' : 'Sign out'),
    ),
  );
}

class _RegistrationForm extends StatefulWidget {
  const _RegistrationForm({required this.state});
  final DriverRegistrationState state;
  @override
  State<_RegistrationForm> createState() => _RegistrationFormState();
}

class _RegistrationFormState extends State<_RegistrationForm> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    final fields = switch (widget.state) {
      RegistrationEditing(:final fields) ||
      RegistrationFailure(:final fields) ||
      RegistrationSubmitting(:final fields) => fields,
      _ => <String, String>{},
    };
    _controllers = {
      for (final key in DriverRegistrationCubit.labels.keys)
        key: TextEditingController(text: fields[key] ?? ''),
    };
  }

  void _change(int step) => context.read<DriverRegistrationCubit>().change({
    for (final entry in _controllers.entries) entry.key: entry.value.text,
  }, step);

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final saving = state is RegistrationSubmitting;
    final step = state is RegistrationEditing ? state.step : 2;
    final keys = step == 0
        ? ['firstName', 'lastName', 'phoneNumber']
        : [
            'vehicleMake',
            'vehicleModel',
            'vehicleYear',
            'vehicleColor',
            'plate',
          ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !saving && step > 0) _change(step - 1);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            [
              'Personal details',
              'Driver and vehicle details',
              'Review and submit',
            ][step],
          ),
          leading: step > 0
              ? BackButton(onPressed: saving ? null : () => _change(step - 1))
              : null,
          actions: saving ? [] : const [_SignOut()],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text('Step ${step + 1} of 3'),
                  const SizedBox(height: 16),
                  Text(
                    step == 2
                        ? 'Confirm your details to finish registration and activate your driver account.'
                        : 'Complete your driver registration. You can return to saved progress later.',
                  ),
                  const SizedBox(height: 24),
                  if (step < 2)
                    for (final key in keys)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: TextFormField(
                          key: ValueKey(key),
                          controller: _controllers[key],
                          enabled: !saving,
                          maxLength: DriverRegistrationCubit.limit(key),
                          keyboardType: key == 'phoneNumber'
                              ? TextInputType.phone
                              : key == 'vehicleYear'
                              ? TextInputType.number
                              : TextInputType.text,
                          decoration: InputDecoration(
                            labelText: DriverRegistrationCubit.labels[key],
                          ),
                          validator: (value) =>
                              DriverRegistrationCubit.validate(
                                key,
                                value ?? '',
                              ),
                          onChanged: (_) => _change(step),
                        ),
                      ),
                  if (step == 2) ...[
                    for (final entry in DriverRegistrationCubit.labels.entries)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(entry.value),
                        subtitle: Text(_controllers[entry.key]!.text.trim()),
                      ),
                    TextButton(
                      onPressed: saving ? null : () => _change(0),
                      child: const Text('Edit personal details'),
                    ),
                    TextButton(
                      onPressed: saving ? null : () => _change(1),
                      child: const Text('Edit vehicle details'),
                    ),
                  ],
                  if (state is RegistrationEditing && state.error != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        state.error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (state is RegistrationFailure)
                    Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Registration not confirmed',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            state.message,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                          const Text(
                            'Your details are still here. Retry or sign out and return later.',
                          ),
                        ],
                      ),
                    ),
                  if (state is RegistrationEditing && state.draftSaved)
                    const Text('Progress saved to your account.'),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: saving
                        ? null
                        : () {
                            if (step < 2) {
                              if (_form.currentState!.validate()) {
                                _change(step + 1);
                              }
                            } else {
                              context.read<DriverRegistrationCubit>().submit();
                            }
                          },
                    child: Text(
                      saving
                          ? 'Finishing registration…'
                          : step == 2
                          ? state is RegistrationFailure
                                ? 'Retry'
                                : 'Confirm and finish registration'
                          : 'Continue',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
