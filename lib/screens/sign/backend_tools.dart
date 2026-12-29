import 'dart:typed_data';

import 'package:app_locale/app_locale.dart';
import 'package:auth_bloc/auth_bloc.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gsmlg_backend/gsmlg_backend.dart';
import 'package:ip_db/ip_db.dart';

/// Each operation is explicit and bound to the device shown on the account page.
/// The local IP database and the user's WHOIS preference stay independent.
class BackendTools extends StatelessWidget {
  const BackendTools({super.key, required this.overview});
  final BackendOverview overview;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      children: [
        for (final (service, title, icon) in [
          ('dns', l10n.backendDns, Icons.dns_outlined),
          ('ip_location', l10n.backendIP, Icons.public),
          ('ocr', l10n.backendOcr, Icons.document_scanner_outlined),
        ])
          if (overview.services.contains(service))
            ListTile(
              leading: Icon(icon),
              title: Text(title),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                final session = context.read<BackendSession>();
                showDialog<void>(
                  context: context,
                  builder: (_) => _CloudRequest(
                    session: session,
                    overview: overview,
                    service: service,
                    title: title,
                  ),
                );
              },
            ),
      ],
    );
  }
}

class _CloudRequest extends StatefulWidget {
  const _CloudRequest({
    required this.session,
    required this.overview,
    required this.service,
    required this.title,
  });
  final BackendSession session;
  final BackendOverview overview;
  final String service;
  final String title;

  @override
  State<_CloudRequest> createState() => _CloudRequestState();
}

class _CloudRequestState extends State<_CloudRequest> {
  final _input = TextEditingController();
  String _type = BackendClient.dnsTypes.first;
  XFile? _image;
  bool _busy = false;
  String? _result;
  bool _failed = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _result = null;
      _image = null;
      _failed = false;
    });
    try {
      final image = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'PNG / JPEG',
            extensions: ['png', 'jpg', 'jpeg'],
            mimeTypes: ['image/png', 'image/jpeg'],
            uniformTypeIdentifiers: ['public.png', 'public.jpeg'],
          ),
        ],
      );
      if (image != null && await image.length() > BackendClient.maxImageBytes) {
        throw const FormatException();
      }
      _image = image;
    } on Object {
      _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String> _request() async {
    final session = widget.session;
    final account = widget.overview;
    final query = _input.text.trim();
    switch (widget.service) {
      case 'dns':
        return (await session.dns(account, query, _type)).join('\n');
      case 'ip_location':
        final data = await session.ipLocation(account, query);
        if (data == null) return '';
        final ip = IpLocation.fromMmdbRecord(data);
        return [
          ip.displayName,
          if (ip.hasCoordinates) '${ip.latitude}, ${ip.longitude}',
          ?ip.timezone,
        ].join('\n');
      case 'ocr':
        final buffer = BytesBuilder(copy: false);
        await for (final bytes in _image!.openRead()) {
          if (!mounted ||
              buffer.length + bytes.length > BackendClient.maxImageBytes) {
            throw const FormatException();
          }
          buffer.add(bytes);
        }
        if (!mounted) return '';
        return session.ocr(account, buffer.takeBytes());
      default:
        throw StateError('Unknown service.');
    }
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _failed = false;
      _result = null;
    });
    try {
      _result = await _request();
    } on Object {
      _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ocr = widget.service == 'ocr';
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: SizedBox(
        width: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.overview.profile.origin),
            const SizedBox(height: 12),
            if (ocr) ...[
              Text(l10n.backendUploadNotice),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _busy ? null : _pick,
                child: Text(l10n.backendImage),
              ),
              if (_image != null) Text(_image!.name),
            ] else ...[
              TextField(
                controller: _input,
                enabled: !_busy,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  hintText: widget.service == 'dns' ? 'example.org' : '1.1.1.1',
                ),
                onChanged: (_) => setState(() {
                  _result = null;
                  _failed = false;
                }),
              ),
              if (widget.service == 'dns')
                DropdownButtonFormField<String>(
                  initialValue: _type,
                  decoration: InputDecoration(
                    labelText: l10n.backendRecordType,
                  ),
                  items: [
                    for (final type in BackendClient.dnsTypes)
                      DropdownMenuItem(value: type, child: Text(type)),
                  ],
                  onChanged: _busy
                      ? null
                      : (type) => setState(() {
                          _type = type!;
                          _result = null;
                          _failed = false;
                        }),
                ),
              if (widget.service == 'ip_location')
                const Text('IP Geolocation by DB-IP.com'),
            ],
            const SizedBox(height: 12),
            if (_busy) const LinearProgressIndicator(),
            if (_failed) Text(l10n.backendToolFailure),
            if (_result case final String text)
              SelectableText(text.isEmpty ? l10n.backendEmpty : text),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.close),
        ),
        FilledButton(
          onPressed:
              _busy || (ocr ? _image == null : _input.text.trim().isEmpty)
              ? null
              : _submit,
          child: Text(l10n.backendSend),
        ),
      ],
    );
  }
}
