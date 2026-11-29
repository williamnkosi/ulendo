import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'driver_details_cubit.dart';
import 'driver_details_repository.dart';

class DriverDetailsPage extends StatelessWidget {
  const DriverDetailsPage({super.key, this.repository});
  final DriverDetailsRepository? repository;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) =>
        DriverDetailsCubit(repository ?? DriverDetailsRepository())..load(),
    child: const _DriverDetailsForm(),
  );
}

class _DriverDetailsForm extends StatefulWidget {
  const _DriverDetailsForm();

  @override
  State<_DriverDetailsForm> createState() => _DriverDetailsFormState();
}

class _DriverDetailsFormState extends State<_DriverDetailsForm> {
  static const _labels = {
    'name': 'Driver name',
    'vehicleMake': 'Vehicle make',
    'vehicleModel': 'Vehicle model',
    'vehicleColor': 'Vehicle colour',
    'plate': 'Number plate',
  };
  final _controllers = {
    for (final key in _labels.keys) key: TextEditingController(),
  };

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Driver and vehicle details')),
    body: BlocConsumer<DriverDetailsCubit, DriverDetailsState>(
      listener: (_, state) {
        if (state case DriverDetailsReady(details: final details?)) {
          final values = {
            'name': details.name,
            'vehicleMake': details.vehicleMake,
            'vehicleModel': details.vehicleModel,
            'vehicleColor': details.vehicleColor,
            'plate': details.plate,
          };
          for (final entry in values.entries) {
            _controllers[entry.key]!.text = entry.value;
          }
        }
      },
      builder: (context, state) {
        final blocker = switch (state) {
          DriverDetailsLoading() => const Center(
            child: CircularProgressIndicator(),
          ),
          DriverDetailsLoadFailure(:final message) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message),
                ElevatedButton(
                  onPressed: () => context.read<DriverDetailsCubit>().load(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
          DriverDetailsReady() ||
          DriverDetailsSaving() ||
          DriverDetailsSaved() ||
          DriverDetailsFailure() => null,
        };
        if (blocker != null) return blocker;
        final saving = state is DriverDetailsSaving;
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text(
              'Riders will see these details to identify you and your vehicle. Updates apply to your next ride.',
            ),
            for (final entry in _labels.entries)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: TextField(
                  controller: _controllers[entry.key],
                  enabled: !saving,
                  maxLength: entry.key == 'name'
                      ? 100
                      : entry.key == 'plate'
                      ? 20
                      : 50,
                  decoration: InputDecoration(labelText: entry.value),
                  textCapitalization: entry.key == 'plate'
                      ? TextCapitalization.characters
                      : TextCapitalization.words,
                ),
              ),
            if (state case DriverDetailsFailure(:final message))
              Text(
                message,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (state is DriverDetailsSaved) const Text('Details saved.'),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () => context.read<DriverDetailsCubit>().save({
                      for (final entry in _controllers.entries)
                        entry.key: entry.value.text,
                    }),
              child: Text(saving ? 'Saving…' : 'Save details'),
            ),
          ],
        );
      },
    ),
  );
}
