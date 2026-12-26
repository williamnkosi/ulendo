import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:ulendo_core/auth/auth_repository.dart';

part 'account_sign_out_cubit.freezed.dart';

@freezed
sealed class AccountSignOutState with _$AccountSignOutState {
  const factory AccountSignOutState.idle() = AccountSignOutIdle;
  const factory AccountSignOutState.signingOut() = AccountSignOutSigningOut;
  const factory AccountSignOutState.signedOut() = AccountSignOutSignedOut;
  const factory AccountSignOutState.failure(String message) =
      AccountSignOutFailure;
}

class AccountSignOutCubit extends Cubit<AccountSignOutState> {
  AccountSignOutCubit({
    required AuthRepository authRepository,
    Duration timeout = const Duration(seconds: 10),
  }) : this._(authRepository, timeout);

  AccountSignOutCubit._(this._authRepository, this._timeout)
    : super(const AccountSignOutState.idle());

  final AuthRepository _authRepository;
  final Duration _timeout;

  Future<void> signOut() async {
    if (isClosed || state is AccountSignOutSigningOut) return;
    emit(const AccountSignOutState.signingOut());
    try {
      await _authRepository.signOut().timeout(_timeout);
      if (isClosed) return;
      emit(const AccountSignOutState.signedOut());
    } catch (_) {
      if (isClosed) return;
      emit(
        const AccountSignOutState.failure(
          'Unable to sign out. Please try again.',
        ),
      );
    }
  }
}
