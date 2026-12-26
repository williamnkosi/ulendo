import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_models/ulendo_models.dart';

import '../user_data_form/profile_validation.dart';
import 'profile_edit_cubit.dart';

class EditProfilePage extends StatefulWidget {
  const EditProfilePage({
    super.key,
    required this.profile,
    this.userDataRepository,
    this.userDataBloc,
  });

  final UserModel profile;
  final UserDataRepository? userDataRepository;
  final UserDataBloc? userDataBloc;

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _firstNameController;
  late final TextEditingController _lastNameController;
  late final TextEditingController _phoneNumberController;

  @override
  void initState() {
    super.initState();
    _firstNameController = TextEditingController(
      text: widget.profile.firstName,
    );
    _lastNameController = TextEditingController(text: widget.profile.lastName);
    _phoneNumberController = TextEditingController(
      text: widget.profile.phoneNumber,
    );
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneNumberController.dispose();
    super.dispose();
  }

  void _submit(BuildContext context) {
    final cubit = context.read<ProfileEditCubit>();
    if (cubit.state is ProfileEditSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    cubit.saveProfile(
      uid: widget.profile.uid,
      firstName: _firstNameController.text,
      lastName: _lastNameController.text,
      phoneNumber: _phoneNumberController.text,
      profileImageUrl: widget.profile.profileImageUrl,
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ProfileEditCubit>(
      create: (context) => ProfileEditCubit(
        userDataRepository:
            widget.userDataRepository ?? context.read<UserDataRepository>(),
      ),
      child: Scaffold(
        appBar: AppBar(title: const Text('Personal details')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Form(
                  key: _formKey,
                  child: BlocConsumer<ProfileEditCubit, ProfileEditState>(
                    listener: (context, state) {
                      if (state case ProfileEditSuccess(:final profile)) {
                        final bloc =
                            widget.userDataBloc ??
                            _maybeRead<UserDataBloc>(context);
                        bloc?.add(UserDataChanged(profile));
                        Navigator.of(context).pop(true);
                      }
                    },
                    builder: (context, state) {
                      final isSaving = state is ProfileEditSaving;
                      final errorMessage = switch (state) {
                        ProfileEditFailure(:final message) => message,
                        _ => null,
                      };

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            initialValue: widget.profile.email,
                            readOnly: true,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _firstNameController,
                            enabled: !isSaving,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'First Name',
                            ),
                            validator: validateProfileName,
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _lastNameController,
                            enabled: !isSaving,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Last Name',
                            ),
                            validator: validateProfileName,
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _phoneNumberController,
                            enabled: !isSaving,
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submit(context),
                            decoration: const InputDecoration(
                              labelText: 'Phone Number',
                            ),
                            validator: validateProfilePhone,
                          ),
                          const SizedBox(height: 24),
                          if (errorMessage != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  errorMessage,
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                            ),
                          ElevatedButton(
                            onPressed: isSaving ? null : () => _submit(context),
                            child: Text(
                              isSaving ? 'Saving...' : 'Save changes',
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
    );
  }
}

T? _maybeRead<T>(BuildContext context) {
  try {
    return context.read<T>();
  } on ProviderNotFoundException {
    return null;
  }
}
