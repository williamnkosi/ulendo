import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ulendo_core/ulendo_core.dart';
import 'package:ulendo_models/ulendo_models.dart';
import 'package:ulendo_ui/theme/tokens/app_radii.dart';
import 'package:ulendo_ui/theme/tokens/app_spacing.dart';

import 'account_sign_out_cubit.dart';
import 'edit_profile_page.dart';

class AccountPage extends StatelessWidget {
  const AccountPage({
    super.key,
    this.fallbackEmail,
    this.authRepository,
    this.userDataRepository,
  });

  final String? fallbackEmail;
  final AuthRepository? authRepository;
  final UserDataRepository? userDataRepository;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<AccountSignOutCubit>(
      create: (context) => AccountSignOutCubit(
        authRepository: authRepository ?? context.read<AuthRepository>(),
      ),
      child: _AccountView(
        fallbackEmail: fallbackEmail,
        userDataRepository: userDataRepository,
      ),
    );
  }
}

class _AccountView extends StatelessWidget {
  const _AccountView({this.fallbackEmail, this.userDataRepository});

  final String? fallbackEmail;
  final UserDataRepository? userDataRepository;

  String _initials(UserModel? profile) {
    final first = profile?.firstName.trim() ?? '';
    final last = profile?.lastName.trim() ?? '';
    final firstInitial = first.isNotEmpty ? first[0].toUpperCase() : '';
    final lastInitial = last.isNotEmpty ? last[0].toUpperCase() : '';
    return '$firstInitial$lastInitial';
  }

  String _fullName(UserModel? profile) {
    final first = profile?.firstName.trim() ?? '';
    final last = profile?.lastName.trim() ?? '';
    return [first, last].where((part) => part.isNotEmpty).join(' ');
  }

  Future<void> _openEditProfile(BuildContext context, UserModel profile) async {
    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EditProfilePage(
          profile: profile,
          userDataRepository:
              userDataRepository ?? context.read<UserDataRepository>(),
          userDataBloc: context.read<UserDataBloc>(),
        ),
      ),
    );
    if (updated == true && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Profile updated')));
    }
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final cubit = context.read<AccountSignOutCubit>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You will need to sign in again to book rides.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await cubit.signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<AppSpacing>() ?? defaultAppSpacing;
    final radii = theme.extension<AppRadii>() ?? defaultAppRadii;

    Widget group(List<Widget> children) => Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(radii.m),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );

    Widget heading(String text) => Padding(
      padding: EdgeInsets.only(top: spacing.l, bottom: spacing.s),
      child: Text(text, style: theme.textTheme.titleMedium),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: SafeArea(
        child: BlocBuilder<UserDataBloc, UserDataState>(
          builder: (context, userState) {
            final profile = userState.userProfile;
            final initials = _initials(profile);
            final fullName = _fullName(profile);
            final phone = profile?.phoneNumber.trim() ?? '';
            final rawEmail = profile?.email.trim() ?? '';
            final email = rawEmail.isNotEmpty
                ? rawEmail
                : (fallbackEmail?.trim() ?? '');

            return SingleChildScrollView(
              padding: EdgeInsets.all(spacing.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: CircleAvatar(
                      radius: 44,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: initials.isNotEmpty
                          ? Text(
                              initials,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                color: theme.colorScheme.primary,
                              ),
                            )
                          : Icon(
                              Icons.person_outline,
                              size: 44,
                              color: theme.colorScheme.primary,
                            ),
                    ),
                  ),
                  SizedBox(height: spacing.m),
                  if (fullName.isNotEmpty)
                    Text(
                      fullName,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall,
                    ),
                  if (phone.isNotEmpty) ...[
                    SizedBox(height: spacing.xs),
                    Text(
                      phone,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                    ),
                  ],
                  if (email.isNotEmpty) ...[
                    SizedBox(height: spacing.xs),
                    Text(
                      email,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  heading('Your account'),
                  group([
                    ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: const Text('Personal details'),
                      subtitle: const Text('Edit your name and phone number'),
                      trailing: const Icon(Icons.chevron_right),
                      enabled: profile != null,
                      onTap: profile == null
                          ? null
                          : () => _openEditProfile(context, profile),
                    ),
                  ]),
                  heading('About'),
                  group([
                    const ListTile(
                      leading: Icon(Icons.info_outline),
                      title: Text('About Ulendo'),
                      subtitle: Text('Version 0.1.0'),
                    ),
                  ]),
                  SizedBox(height: spacing.l),
                  BlocConsumer<AccountSignOutCubit, AccountSignOutState>(
                    listener: (context, state) {
                      if (state case AccountSignOutFailure(:final message)) {
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(SnackBar(content: Text(message)));
                      }
                    },
                    builder: (context, state) {
                      final isSigningOut = state is AccountSignOutSigningOut;
                      return OutlinedButton(
                        onPressed: isSigningOut
                            ? null
                            : () => _confirmSignOut(context),
                        child: Row(
                          children: [
                            const Icon(Icons.logout),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                isSigningOut ? 'Signing out...' : 'Sign out',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
