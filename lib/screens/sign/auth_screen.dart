import 'dart:convert';

import 'package:app_locale/app_locale.dart';
import 'package:auth_bloc/auth_bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:gsmlg/screens/sign/backend_tools.dart';

/// An optional connection. Local tools and third-party providers do not
/// require an account with the GSMLG service.
class AuthScreen extends StatefulWidget {
  static const name = 'Auth';
  static const path = '/auth';

  const AuthScreen({super.key, required this.agentsRoute});

  final String agentsRoute;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _url = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _device = TextEditingController(text: defaultTargetPlatform.name);
  bool _register = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _url.dispose();
    _email.dispose();
    _password.dispose();
    _device.dispose();
    super.dispose();
  }

  void _refresh() => context.read<AuthBloc>().add(const AuthSyncState());

  void _submit() {
    if (_form.currentState?.validate() != true) return;
    context.read<AuthBloc>().add(
      AuthSignIn(
        url: _url.text.trim(),
        email: _email.text.trim(),
        password: _password.text,
        deviceName: _device.text.trim(),
        register: _register,
      ),
    );
    _password.clear();
    _obscure = true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
        title: const Text('GSMLG Backend'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: BlocBuilder<AuthBloc, AuthState>(
              builder: (context, state) {
                if (state is AuthInitial || state is AuthLoading) {
                  return const Center(child: CircularProgressIndicator());
                }
                final profile = switch (state) {
                  AuthSuccess() => state.overview.profile,
                  AuthFailure() => state.profile,
                  _ => null,
                };
                return ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    if (state is AuthFailure)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          switch (state.reason) {
                            AuthError.unauthorized => l10n.backendUnauthorized,
                            AuthError.invalid => l10n.backendInvalid,
                            AuthError.registrationDisabled =>
                              l10n.backendRegistrationDisabled,
                            AuthError.rateLimited => l10n.backendRateLimited,
                            AuthError.unavailable => l10n.backendUnavailable,
                            AuthError.signOut => l10n.backendLogoutFailed,
                          },
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (profile == null)
                      _signIn(context)
                    else ...[
                      ListTile(
                        leading: const Icon(Icons.account_circle_outlined),
                        title: Text(
                          state is AuthSuccess
                              ? state.overview.email
                              : l10n.backendAccount,
                        ),
                        subtitle: Text(profile.origin),
                        trailing: IconButton(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          tooltip: l10n.logCenterRefresh,
                        ),
                      ),
                      if (state is AuthSuccess)
                        ..._details(context, state.overview),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: () {
                          _register = false;
                          _email.clear();
                          context.read<AuthBloc>().add(const AuthSignOut());
                        },
                        icon: const Icon(Icons.logout),
                        label: Text(l10n.backendLogout),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _signIn(BuildContext context) {
    final l10n = context.l10n;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Text(l10n.backendIntro),
          TextFormField(
            controller: _url,
            autocorrect: false,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: l10n.backplaneServiceUrl,
              hintText: BackendSession.defaultOrigin,
              prefixIcon: const Icon(Icons.link),
            ),
            validator: (value) {
              final uri = Uri.tryParse(value!.trim());
              if (uri == null ||
                  uri.host.isEmpty ||
                  uri.userInfo.isNotEmpty ||
                  uri.hasQuery ||
                  uri.hasFragment ||
                  (uri.path.isNotEmpty && uri.path != '/') ||
                  !(uri.scheme == 'https' ||
                      uri.scheme == 'http' &&
                          const [
                            'localhost',
                            '127.0.0.1',
                            '::1',
                          ].contains(uri.host))) {
                return l10n.backendOrigin;
              }
              return null;
            },
          ),
          TextFormField(
            controller: _email,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: l10n.backendEmail,
              prefixIcon: const Icon(Icons.alternate_email),
            ),
            validator: (value) =>
                value!.trim().contains('@') &&
                    utf8.encode(value.trim()).length <= 254
                ? null
                : l10n.backendInvalid,
          ),
          TextFormField(
            controller: _password,
            autocorrect: false,
            enableSuggestions: false,
            obscureText: _obscure,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: l10n.backendPassword,
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                tooltip: l10n.backendShowPassword,
              ),
            ),
            validator: (value) =>
                value!.runes.length >= 8 && utf8.encode(value).length <= 72
                ? null
                : l10n.backendPasswordRule,
          ),
          TextFormField(
            controller: _device,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: l10n.backendDevice,
              prefixIcon: const Icon(Icons.devices),
            ),
            validator: (value) =>
                value!.trim().isNotEmpty && value.trim().runes.length <= 100
                ? null
                : l10n.backendInvalid,
          ),
          FilledButton(
            onPressed: _submit,
            child: Text(_register ? l10n.backendRegister : l10n.backendLogin),
          ),
          TextButton(
            onPressed: () => setState(() => _register = !_register),
            child: Text(_register ? l10n.backendLogin : l10n.backendRegister),
          ),
        ],
      ),
    );
  }

  List<Widget> _details(BuildContext context, BackendOverview overview) {
    final l10n = context.l10n;
    final profile = overview.profile;
    final usage = overview.usage;
    return [
      const Divider(),
      if (overview.incomplete) Text(l10n.backendIncomplete),
      ListTile(
        title: Text(l10n.backendServices),
        subtitle: Text(
          overview.services
              .map(
                (service) => switch (service) {
                  'models' => l10n.backplaneModels,
                  'chat_completions' => l10n.backplaneCompletions,
                  'messages' => 'Anthropic Messages',
                  'responses' => l10n.backplaneResponses,
                  'usage' => l10n.logCenterUsageLogs,
                  'whois' => l10n.backendWhois,
                  'dns' => l10n.backendDns,
                  'ip_location' => l10n.backendIP,
                  'ocr' => l10n.backendOcr,
                  'devices' => l10n.backendDevices,
                  _ => service,
                },
              )
              .join(' · '),
        ),
      ),
      if (overview.services.contains('devices')) _Devices(overview: overview),
      if (overview.services.contains('whois'))
        SwitchListTile(
          title: Text(l10n.backendWhois),
          subtitle: Text(l10n.backendWhoisHelp),
          value: profile.cloudWhois,
          onChanged: (enabled) =>
              context.read<AuthBloc>().add(AuthCloudWhois(enabled)),
        ),
      BackendTools(overview: overview),
      if (usage != null) ...[
        const Divider(),
        for (final item in [
          (l10n.backendRequests, 'total_requests'),
          (l10n.backendTokens, 'total_tokens'),
          (l10n.backendRpm, 'rate_limit_rpm'),
          (l10n.backendRpd, 'rate_limit_rpd'),
        ])
          if (usage[item.$2] != null)
            ListTile(
              dense: true,
              title: Text(item.$1),
              trailing: Text(usage[item.$2].toString()),
            ),
      ],
      if (overview.services.contains('models')) ...[
        const Divider(),
        ListTile(
          title: Text(l10n.backplaneModels),
          subtitle: Text(
            profile.models.isEmpty
                ? l10n.backplaneNoModels
                : l10n.backendModelsHelp,
          ),
          trailing: profile.models.isEmpty
              ? null
              : const Icon(Icons.chevron_right),
          onTap: profile.models.isEmpty
              ? null
              : () => context.goNamed(widget.agentsRoute),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final model in profile.models) Chip(label: Text(model)),
          ],
        ),
      ],
    ];
  }
}

class _Devices extends StatefulWidget {
  const _Devices({required this.overview});
  final BackendOverview overview;

  @override
  State<_Devices> createState() => _DevicesState();
}

class _DevicesState extends State<_Devices> {
  Future<List<Map<String, dynamic>>>? _devices;
  bool _revoking = false;

  void _load() {
    setState(() {
      _devices = context.read<BackendSession>().devices(widget.overview);
    });
  }

  Future<void> _revoke(String id, String name) async {
    final l10n = context.l10n;
    final session = context.read<BackendSession>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.backendRevoke),
        content: Text('$name\n\n${l10n.backendRevokeConfirm}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.backendRevoke),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _revoking = true);
    try {
      await session.revokeDevice(widget.overview, id);
      if (mounted) _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.backendDeviceFailure)));
      }
    } finally {
      if (mounted) setState(() => _revoking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ExpansionTile(
      title: Text(l10n.backendDevices),
      onExpansionChanged: (open) {
        if (open) _load();
      },
      children: [
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _devices,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return ListTile(
                title: Text(l10n.backendDeviceFailure),
                trailing: TextButton(onPressed: _load, child: Text(l10n.retry)),
              );
            }
            if (!snapshot.hasData || _revoking) {
              return const LinearProgressIndicator();
            }
            return Column(
              children: [
                for (final device in snapshot.data!)
                  if (device case {
                    'name': final String name,
                    'id': final String id,
                  })
                    ListTile(
                      title: Text(name),
                      subtitle: Text(
                        id == widget.overview.deviceId
                            ? l10n.activityMonitorThisDevice
                            : device['last_active_at']?.toString() ?? id,
                      ),
                      trailing: id == widget.overview.deviceId
                          ? null
                          : IconButton(
                              tooltip: l10n.backendRevoke,
                              icon: const Icon(Icons.link_off),
                              onPressed: () => _revoke(id, name),
                            ),
                    ),
              ],
            );
          },
        ),
      ],
    );
  }
}
