part of 'bloc.dart';

sealed class AuthEvent {
  const AuthEvent();
}

final class AuthSyncState extends AuthEvent {
  const AuthSyncState();
}

final class AuthSignOut extends AuthEvent {
  const AuthSignOut();
}

final class AuthCloudWhois extends AuthEvent {
  const AuthCloudWhois(this.enabled);
  final bool enabled;
}

final class AuthSignIn extends AuthEvent {
  const AuthSignIn({
    required this.url,
    required this.email,
    required this.password,
    required this.deviceName,
    required this.register,
  });

  final String url;
  final String email;
  final String password;
  final String deviceName;
  final bool register;

  @override
  String toString() => 'AuthSignIn(redacted)';
}
