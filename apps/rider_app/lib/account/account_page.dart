import 'package:flutter/material.dart';

import '../user_data_form/profile_sign_out_button.dart';

/// A placeholder screen for the Account feature/tab.
class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: const Center(child: ProfileSignOutButton()),
    );
  }
}
