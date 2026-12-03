import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/auth/auth_repository.dart';

class ProfileSignOutButton extends StatefulWidget {
  const ProfileSignOutButton({super.key, this.authRepository});

  final AuthRepository? authRepository;

  @override
  State<ProfileSignOutButton> createState() => _ProfileSignOutButtonState();
}

class _ProfileSignOutButtonState extends State<ProfileSignOutButton> {
  bool _busy = false;

  Future<void> _signOut() async {
    setState(() => _busy = true);
    try {
      await (widget.authRepository ?? context.read<AuthRepository>())
          .signOut()
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to sign out. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: _busy ? null : _signOut,
    child: Text(_busy ? 'Signing out...' : 'Sign out'),
  );
}
