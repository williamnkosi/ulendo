import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_places_autocomplete_text_field/google_places_autocomplete_text_field.dart'
    as google_places;
import 'package:logging/logging.dart';

import '../trip_management_bloc/index.dart';
import 'ride_location_repository.dart';
import 'ride_locations_cubit.dart';
import 'trip_status_view.dart';

class RideRequestPage extends StatelessWidget {
  const RideRequestPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => RideLocationsCubit(repository: RideLocationRepository()),
    child: BlocBuilder<TripManagementBloc, TripManagementState>(
      builder: (context, state) {
        final showTrip = state is TripRequesting || state.activeRideId != null;
        // Keep the draft and controllers mounted while the request is sent.
        return IndexedStack(
          index: showTrip ? 1 : 0,
          children: [
            const _RideRequestForm(),
            Scaffold(
              appBar: AppBar(title: const Text('Your Ride')),
              body: TripStatusView(state: state),
            ),
          ],
        );
      },
    ),
  );
}

class _RideRequestForm extends StatefulWidget {
  const _RideRequestForm();

  @override
  State<_RideRequestForm> createState() => _RideRequestPageState();
}

class _RideRequestPageState extends State<_RideRequestForm> {
  final logger = Logger('RiderHomeRequestForm');

  final _config = google_places.GoogleApiConfig(
    apiKey: dotenv.env['GOOGLE_PLACES_API_KEY'] ?? '',
    fetchPlaceDetailsWithCoordinates: true,
  );

  final _pickupController = TextEditingController();
  final _dropoffController = TextEditingController();

  late final RideLocationsCubit _locations;

  @override
  void initState() {
    super.initState();
    _locations = context.read<RideLocationsCubit>();
    _pickupController.addListener(_pickupEdited);
    _dropoffController.addListener(_dropoffEdited);
  }

  void _pickupEdited() =>
      _locations.textChanged(RideLocationField.pickup, _pickupController.text);
  void _dropoffEdited() => _locations.textChanged(
    RideLocationField.dropoff,
    _dropoffController.text,
  );

  @override
  void dispose() {
    _pickupController.removeListener(_pickupEdited);
    _dropoffController.removeListener(_dropoffEdited);
    _pickupController.dispose();
    _dropoffController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Request a Ride'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Form(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Pickup Location Field
              google_places.GooglePlacesAutoCompleteTextFormField(
                config: _config,
                textEditingController: _pickupController,
                decoration: const InputDecoration(
                  hintText: 'Enter your pickup location',
                  labelText: 'Pickup Location',
                  prefixIcon: Icon(Icons.location_on),
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 12.0,
                  ),
                ),
                maxLines: 1,
                overlayContainerBuilder: (child) => Material(
                  elevation: 1.0,
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  child: child,
                ),
                onPredictionWithCoordinatesReceived: (prediction) {
                  if (!mounted) return;
                  _locations.resolved(RideLocationField.pickup, prediction);
                },
                onSuggestionClicked: (prediction) {
                  if (!mounted) return;
                  _pickupController.text = prediction.description ?? '';
                  _locations.selected(RideLocationField.pickup, prediction);
                },
                onError: (_) {
                  if (!mounted) return;
                  _locations.lookupFailed(RideLocationField.pickup);
                },
                minInputLength: 3,
              ),
              const SizedBox(height: 24),

              // Drop-off Location Field
              google_places.GooglePlacesAutoCompleteTextFormField(
                config: _config,
                textEditingController: _dropoffController,
                decoration: const InputDecoration(
                  hintText: 'Enter your drop-off location',
                  labelText: 'Drop-off Location',
                  prefixIcon: Icon(Icons.location_on_outlined),
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 12.0,
                  ),
                ),
                maxLines: 1,
                overlayContainerBuilder: (child) => Material(
                  elevation: 1.0,
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  child: child,
                ),
                onPredictionWithCoordinatesReceived: (prediction) {
                  if (!mounted) return;
                  _locations.resolved(RideLocationField.dropoff, prediction);
                },
                onSuggestionClicked: (prediction) {
                  if (!mounted) return;
                  _dropoffController.text = prediction.description ?? '';
                  _locations.selected(RideLocationField.dropoff, prediction);
                },
                onError: (_) {
                  if (!mounted) return;
                  _locations.lookupFailed(RideLocationField.dropoff);
                },
                minInputLength: 3,
              ),
              const SizedBox(height: 24),

              // Search/Start Button
              BlocBuilder<TripManagementBloc, TripManagementState>(
                builder: (context, state) {
                  final isLoading = switch (state) {
                    TripRequesting() ||
                    TripLoading() ||
                    TripSearching() ||
                    TripOffered() ||
                    TripCancelling() => true,
                    TripInitial() ||
                    TripAccepted() ||
                    WaitingForPickup() ||
                    TripInProgress() ||
                    TripCompleted() ||
                    TripEnded() ||
                    TripError() => false,
                  };

                  return BlocBuilder<RideLocationsCubit, RideLocationsState>(
                    builder: (context, locations) {
                      final (request, error) = switch (locations) {
                        RideLocationsInitial() => (null, null),
                        RideLocationsPending() => (null, null),
                        RideLocationsReady() => (locations, null),
                        RideLocationsFailure(:final message) => (null, message),
                      };
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (state is TripError && state.activeRideId == null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  'Unable to request your ride. Your locations are saved. Please try again.',
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                            ),
                          if (error != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                error,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          ElevatedButton(
                            onPressed:
                                isLoading ||
                                    state.activeRideId != null ||
                                    request == null
                                ? null
                                : () {
                                    final currentRequest = _locations.request;
                                    if (currentRequest == null) return;
                                    logger.info('Search Rides button pressed');

                                    context.read<TripManagementBloc>().add(
                                      RequestTripEvent(
                                        pickup: currentRequest.pickup,
                                        dropoff: currentRequest.dropoff,
                                      ),
                                    );
                                  },
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                vertical: 16.0,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8.0),
                              ),
                            ),
                            child: Text(
                              isLoading
                                  ? 'Requesting...'
                                  : state is TripError
                                  ? 'Retry request'
                                  : 'Search Rides',
                              style: const TextStyle(
                                fontSize: 16.0,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
