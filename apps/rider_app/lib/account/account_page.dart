import 'package:flutter/material.dart';
import 'package:ulendo_ui/ulendo_ui.dart';

/// A static preview of the rider account experience.
class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Account')),
    body: const AccountDemoView(
      sampleName: 'Sample rider',
      samplePhone: '+265 000 000 000 (sample)',
      versionLabel: 'Version 0.1.0 (demo)',
    ),
  );
}
