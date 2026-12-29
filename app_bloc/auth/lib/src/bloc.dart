import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:gsmlg_backend/gsmlg_backend.dart';

import 'backend_session.dart';

part 'event.dart';
part 'state.dart';

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc(this._session) : super(const AuthInitial()) {
    on<AuthEvent>(
      _handle,
      transformer: (events, mapper) => events.asyncExpand(mapper),
    );
  }

  final BackendSession _session;

  Future<void> _handle(AuthEvent event, Emitter<AuthState> emit) async {
    final previous = state;
    emit(const AuthLoading());
    try {
      switch (event) {
        case AuthSignOut():
          await _session.logout();
          emit(const AuthSignedOut());
          return;
        case AuthSignIn():
          await _session.authenticate(
            url: event.url,
            email: event.email,
            password: event.password,
            deviceName: event.deviceName,
            register: event.register,
          );
        case AuthCloudWhois():
          if (previous is AuthSuccess &&
              previous.overview.services.contains('whois')) {
            final old = previous.overview;
            emit(AuthSuccess((
              profile: await _session.setCloudWhois(event.enabled),
              email: old.email,
              deviceId: old.deviceId,
              services: old.services,
              usage: old.usage,
              incomplete: old.incomplete,
            )));
            return;
          }
        case AuthSyncState():
          break;
      }
      final overview = await _session.refresh();
      emit(overview == null ? const AuthSignedOut() : AuthSuccess(overview));
    } catch (error) {
      // Neither server response text nor request credentials are UI state.
      final reason = event is AuthSignOut
          ? AuthError.signOut
          : switch (error) {
              RegistrationDisabled() => AuthError.registrationDisabled,
              BackendException(statusCode: 401) => AuthError.unauthorized,
              BackendException(statusCode: 429) => AuthError.rateLimited,
              BackendException(statusCode: 400 || 409 || 422) =>
                AuthError.invalid,
              FormatException() || ArgumentError() => AuthError.invalid,
              _ => AuthError.unavailable,
            };
      emit(AuthFailure(reason, _session.profile));
    }
  }
}
