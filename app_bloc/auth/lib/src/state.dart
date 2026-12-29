part of 'bloc.dart';

sealed class AuthState extends Equatable {
  const AuthState();

  @override
  List<Object?> get props => [];
}

final class AuthInitial extends AuthState {
  const AuthInitial();
}

final class AuthLoading extends AuthState {
  const AuthLoading();
}

final class AuthSuccess extends AuthState {
  const AuthSuccess(this.overview);
  final BackendOverview overview;

  @override
  List<Object?> get props => [overview];
}

enum AuthError {
  unauthorized,
  invalid,
  registrationDisabled,
  rateLimited,
  unavailable,
  signOut,
}

final class AuthFailure extends AuthState {
  const AuthFailure(this.reason, this.profile);
  final AuthError reason;
  final BackendProfile? profile;

  @override
  List<Object?> get props => [reason, profile];
}

final class AuthSignedOut extends AuthState {
  const AuthSignedOut();
}
