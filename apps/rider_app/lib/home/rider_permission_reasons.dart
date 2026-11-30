import 'package:flutter/material.dart';

class RiderPermissionReasons extends StatelessWidget {
  const RiderPermissionReasons({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.location_on_outlined),
        title: Text('Location while using the app'),
        subtitle: Text(
          'Lets Ulendo access your device’s location while the app is open. You can enter pickup and destination manually without granting access.',
        ),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.notifications_outlined),
        title: Text('Notifications'),
        subtitle: Text(
          'Allow Ulendo to display ride updates and driver-arrival alerts on your phone. You can still follow your ride in the app without notifications.',
        ),
      ),
    ],
  );
}
