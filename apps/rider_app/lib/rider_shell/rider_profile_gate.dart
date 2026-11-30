import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/user_data/user_data_bloc.dart';
import 'package:ulendo_core/user_data/user_data_event.dart';
import 'package:ulendo_core/user_data/user_data_state.dart';

import '../home/trip_status_view.dart';
import '../trip_management_bloc/index.dart';
import '../user_data_form/user_data_form.dart';
import '../user_data_form/profile_sign_out_button.dart';

/// Profile recovery must never conceal an assigned ride or destroy a draft.
class RiderProfileGate extends StatelessWidget {
  const RiderProfileGate({
    super.key,
    required this.userId,
    this.email,
    required this.child,
  });

  final String? userId;
  final String? email;
  final Widget child;

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<UserDataBloc, UserDataState>(
    builder: (context, profile) =>
        BlocBuilder<TripManagementBloc, TripManagementState>(
          builder: (context, trip) {
            final profileIndex = switch (profile.status) {
              UserDataStatus.success => 1,
              UserDataStatus.incomplete ||
              UserDataStatus.saving ||
              UserDataStatus.failure => 0,
              UserDataStatus.initial ||
              UserDataStatus.loading ||
              UserDataStatus.loadFailure => 3,
            };
            final followingRide =
                trip is TripRequesting || trip.activeRideId != null;
            final index = followingRide ? 2 : profileIndex;
            return IndexedStack(
              index: index,
              children:
                  [
                        UserDataForm(
                          key: ValueKey(userId),
                          userId: userId,
                          email: email,
                          userProfile: profile.userProfile,
                        ),
                        child,
                        Scaffold(
                          appBar: AppBar(title: const Text('Your Ride')),
                          body: TripStatusView(state: trip),
                        ),
                        Scaffold(
                          body: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child:
                                  profile.status == UserDataStatus.loadFailure
                                  ? Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Text(
                                          'Unable to load your profile. Check your connection and retry.',
                                        ),
                                        const SizedBox(height: 16),
                                        ElevatedButton(
                                          onPressed: userId == null
                                              ? null
                                              : () => context
                                                    .read<UserDataBloc>()
                                                    .add(
                                                      UserDataLoaded(userId!),
                                                    ),
                                          child: const Text('Retry profile'),
                                        ),
                                        const ProfileSignOutButton(),
                                      ],
                                    )
                                  : const CircularProgressIndicator(),
                            ),
                          ),
                        ),
                      ].indexed
                      .map(
                        (entry) => TickerMode(
                          enabled: entry.$1 == index,
                          child: entry.$2,
                        ),
                      )
                      .toList(),
            );
          },
        ),
  );
}
