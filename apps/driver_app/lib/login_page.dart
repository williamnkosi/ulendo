import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:form_validator/form_validator.dart';
import 'package:go_router/go_router.dart';
import 'package:ulendo_core/ulendo_core.dart';

class DriverLoginPage extends StatefulWidget {
  const DriverLoginPage({super.key, this.isSignUp = false});

  final bool isSignUp;

  @override
  State<DriverLoginPage> createState() => _DriverLoginPageState();
}

class _DriverLoginPageState extends State<DriverLoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _hidePassword = true;
  final _emailValidator = ValidationBuilder()
      .required('Email is required')
      .email('Enter a valid email')
      .build();
  final _passwordValidator = ValidationBuilder()
      .required('Password is required')
      .minLength(6, 'Minimum 6 characters')
      .build();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _requestSignIn() {
    if (context.read<AuthBloc>().state is AuthLoading) return;
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    context.read<AuthBloc>().add(
      SignInRequested(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      ),
    );
  }

  void _requestSignUp() {
    if (context.read<AuthBloc>().state is AuthLoading) return;
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    context.read<AuthBloc>().add(
      SignUpRequested(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<AuthBloc, AuthState>(
      listenWhen: (previous, current) => current is AuthFailure,
      listener: (context, state) {
        if (state is AuthFailure) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(state.errorMessage)));
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: () => context.go('/welcome')),
          title: Text(widget.isSignUp ? 'Create driver account' : 'Sign in'),
        ),
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFF7ED), Color(0xFFFFFFFF)],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Card(
                    elevation: 0,
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Form(
                        key: _formKey,
                        child: BlocBuilder<AuthBloc, AuthState>(
                          builder: (context, state) {
                            final isLoading = state is AuthLoading;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ShaderMask(
                                  shaderCallback: (bounds) {
                                    return const LinearGradient(
                                      colors: [
                                        Color(0xFFF97316),
                                        Color(0xFFEF4444),
                                      ],
                                    ).createShader(bounds);
                                  },
                                  child: const Text(
                                    'Ulendo Driver',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 48,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  widget.isSignUp
                                      ? 'Create your driver account'
                                      : 'Sign in to your driver account',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyLarge,
                                ),
                                const SizedBox(height: 28),
                                TextFormField(
                                  controller: _emailController,
                                  keyboardType: TextInputType.emailAddress,
                                  autofillHints: const [AutofillHints.email],
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  enabled: !isLoading,
                                  textInputAction: TextInputAction.next,
                                  decoration: const InputDecoration(
                                    labelText: 'Email',
                                    hintText: 'you@example.com',
                                  ),
                                  validator: (value) =>
                                      _emailValidator(value?.trim()),
                                ),
                                const SizedBox(height: 16),
                                TextFormField(
                                  controller: _passwordController,
                                  obscureText: _hidePassword,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  autofillHints: [
                                    widget.isSignUp
                                        ? AutofillHints.newPassword
                                        : AutofillHints.password,
                                  ],
                                  enabled: !isLoading,
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) {
                                    if (!isLoading) {
                                      widget.isSignUp
                                          ? _requestSignUp()
                                          : _requestSignIn();
                                    }
                                  },
                                  decoration: InputDecoration(
                                    labelText: 'Password',
                                    hintText: widget.isSignUp
                                        ? 'Choose a password'
                                        : 'Enter your password',
                                    helperText: widget.isSignUp
                                        ? 'Use at least 6 characters.'
                                        : null,
                                    suffixIcon: IconButton(
                                      tooltip: _hidePassword
                                          ? 'Show password'
                                          : 'Hide password',
                                      onPressed: isLoading
                                          ? null
                                          : () => setState(
                                              () => _hidePassword =
                                                  !_hidePassword,
                                            ),
                                      icon: Icon(
                                        _hidePassword
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                      ),
                                    ),
                                  ),
                                  validator: widget.isSignUp
                                      ? _passwordValidator
                                      : (value) =>
                                            value == null || value.isEmpty
                                            ? 'Password is required'
                                            : null,
                                ),
                                const SizedBox(height: 24),
                                ElevatedButton(
                                  onPressed: isLoading
                                      ? null
                                      : widget.isSignUp
                                      ? _requestSignUp
                                      : _requestSignIn,
                                  child: Text(
                                    isLoading
                                        ? 'Please wait...'
                                        : widget.isSignUp
                                        ? 'Create driver account'
                                        : 'Sign in',
                                  ),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: isLoading
                                      ? null
                                      : () => context.go(
                                          widget.isSignUp
                                              ? '/sign-in'
                                              : '/sign-up',
                                        ),
                                  child: Text(
                                    widget.isSignUp
                                        ? 'Already have an account? Sign in'
                                        : 'Create driver account',
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
