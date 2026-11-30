import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_models/ulendo_models.dart';

import 'profile_validation.dart';
import 'profile_sign_out_button.dart';

class UserDataForm extends StatefulWidget {
  final UserModel? userProfile;
  final String? userId;
  final String? email;

  const UserDataForm({
    super.key,
    required this.userId,
    this.email,
    this.userProfile,
  });

  @override
  State<UserDataForm> createState() => _UserDataFormState();
}

class _UserDataFormState extends State<UserDataForm> {
  final _formKey = GlobalKey<FormState>();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _phoneNumberController = TextEditingController();
  bool _edited = false;

  @override
  void initState() {
    super.initState();
    _setFormValues(widget.userProfile);
  }

  @override
  void didUpdateWidget(covariant UserDataForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_edited && oldWidget.userProfile != widget.userProfile) {
      _setFormValues(widget.userProfile);
    }
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneNumberController.dispose();
    super.dispose();
  }

  void _setFormValues(UserModel? user) {
    _firstNameController.text = user?.firstName ?? '';
    _lastNameController.text = user?.lastName ?? '';
    _phoneNumberController.text = user?.phoneNumber ?? '';
  }

  void _submit() {
    if (context.read<UserDataBloc>().state.status == UserDataStatus.saving) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final uid = widget.userId;
    if (uid == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('You must be signed in to continue.')),
        );
      return;
    }

    context.read<UserDataBloc>().add(
      UserDataUpdated(
        uid: uid,
        firstName: _firstNameController.text.trim(),
        lastName: _lastNameController.text.trim(),
        phoneNumber: _phoneNumberController.text.trim(),
        profileImageUrl: widget.userProfile?.profileImageUrl,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Complete Your Profile'),
        actions: const [ProfileSignOutButton()],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    child: BlocBuilder<UserDataBloc, UserDataState>(
                      builder: (context, state) {
                        final isLoading = state.status == UserDataStatus.saving;

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Finish setting up your account',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Please add the missing profile details before continuing.',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 20),
                            TextFormField(
                              initialValue: widget.email ?? '',
                              readOnly: true,
                              decoration: const InputDecoration(
                                labelText: 'Email',
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _firstNameController,
                              onChanged: (_) => _edited = true,
                              enabled: !isLoading,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'First Name',
                              ),
                              validator: validateProfileName,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _lastNameController,
                              onChanged: (_) => _edited = true,
                              enabled: !isLoading,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Last Name',
                              ),
                              validator: validateProfileName,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _phoneNumberController,
                              onChanged: (_) => _edited = true,
                              enabled: !isLoading,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) => _submit(),
                              decoration: const InputDecoration(
                                labelText: 'Phone Number',
                              ),
                              validator: validateProfilePhone,
                            ),
                            const SizedBox(height: 22),
                            if (state.status == UserDataStatus.failure)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    'Unable to confirm your saved profile. Your details are still here. Please try again.',
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error,
                                    ),
                                  ),
                                ),
                              ),
                            ElevatedButton(
                              onPressed: isLoading ? null : _submit,
                              child: Text(
                                isLoading ? 'Saving...' : 'Save and Continue',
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
      ),
    );
  }
}
