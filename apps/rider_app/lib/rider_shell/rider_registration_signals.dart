import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/permissions/permissions_bloc.dart';

/// Forwards platform signals; the injected registration repository owns retries.
class RiderRegistrationResumeListener extends StatefulWidget {
  const RiderRegistrationResumeListener({
    super.key,
    required this.onRetry,
    required this.child,
  });

  final VoidCallback onRetry;
  final Widget child;

  @override
  State<RiderRegistrationResumeListener> createState() =>
      _RiderRegistrationResumeListenerState();
}

class _RiderRegistrationResumeListenerState
    extends State<RiderRegistrationResumeListener>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.onRetry();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Resolves PermissionsBloc from the closest feature provider, or explicit test
/// injection. It never owns/closes the supplied bloc or registration repository.
class RiderRegistrationPermissionListener extends StatelessWidget {
  const RiderRegistrationPermissionListener({
    super.key,
    required this.onRetry,
    required this.child,
    this.bloc,
  });

  final VoidCallback onRetry;
  final Widget child;
  final PermissionsBloc? bloc;

  @override
  Widget build(BuildContext context) =>
      BlocListener<PermissionsBloc, PermissionsState>(
        bloc: bloc,
        listener: (_, state) {
          if (state is PermissionsSuccess || state is PermissionsRiderGranted) {
            onRetry();
          }
        },
        child: child,
      );
}
