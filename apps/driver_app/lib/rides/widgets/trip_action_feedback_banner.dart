import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_models/models/ride_command.dart';

import '../bloc/ride_management_bloc.dart';

/// Inline action feedback leaves the confirmed trip and its controls in place.
class TripActionFeedbackBanner extends StatelessWidget {
  const TripActionFeedbackBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocSelector<
      RideManagementBloc,
      RideManagementState,
      TripActionFeedback
    >(
      selector: (state) => state.actionFeedback,
      builder: (context, feedback) {
        final message = switch (feedback) {
          TripActionIdle() => null,
          TripActionReconnecting() =>
            'Connection lost. Trip actions will resume after reconnecting.',
          TripActionSubmitting(:final command) => switch (command) {
            RideCommand.decline => 'Declining ride…',
            RideCommand.accept => 'Accepting ride…',
            RideCommand.arriveAtPickup => 'Confirming arrival…',
            RideCommand.start => 'Starting ride…',
            RideCommand.complete => 'Completing ride…',
          },
          TripActionAwaitingConfirmation() => 'Waiting for trip confirmation…',
          TripActionFailure(:final message) => message,
        };
        if (message == null) return const SizedBox.shrink();
        final failed = feedback is TripActionFailure;
        final colors = Theme.of(context).colorScheme;
        return Semantics(
          liveRegion: true,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: failed ? colors.errorContainer : colors.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                if (failed)
                  Icon(Icons.error_outline, color: colors.onErrorContainer)
                else
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(
                      color: failed
                          ? colors.onErrorContainer
                          : colors.onSecondaryContainer,
                    ),
                  ),
                ),
                if (feedback is TripActionReconnecting)
                  TextButton(
                    onPressed: () => context.read<RideManagementBloc>().add(
                      const RetrySyncEvent(),
                    ),
                    child: const Text('Retry'),
                  ),
                if (failed)
                  TextButton(
                    onPressed: () => context.read<RideManagementBloc>().add(
                      const DismissActionFeedbackEvent(),
                    ),
                    child: const Text('Dismiss'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
