import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:app_database/app_database.dart';
import 'package:app_secure_storage/vault_repository.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import 'invocation_journal.dart';
import 'agent_workspace_repository.dart';

/// Authenticated external status subscriptions. Incoming text never becomes a
/// model prompt. A Telegram button can resolve only a pending local read check
/// for the original bound actor, workspace and session.
class AgentChannels {
  AgentChannels(
    this.db,
    this.vault,
    this.journal, {
    Uri? telegram,
    AgentWorkspaceRepository? workspaces,
    DateTime Function()? now,
  }) : workspaces = workspaces ?? AgentWorkspaceRepository(db),
       telegram = telegram ?? Uri.https('api.telegram.org'),
       now = now ?? DateTime.now {
    _checkEndpoint(this.telegram);
  }
  final AppDatabase db;
  final VaultRepository vault;
  final InvocationJournal journal;
  final AgentWorkspaceRepository workspaces;
  final Uri telegram;
  final DateTime Function() now;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  Timer? _timer;
  Future<void>? _polling, _draining;
  bool _closed = false;
  final issues = <String, String>{};

  static final _key = RegExp(r'^[a-zA-Z0-9_.-]{1,128}$');
  static void _checkEndpoint(Uri u) {
    if (u.host.isEmpty ||
        (u.scheme != 'https' &&
            !(u.scheme == 'http' &&
                (InternetAddress.tryParse(u.host)?.isLoopback ?? false))) ||
        u.hasQuery ||
        u.hasFragment ||
        u.userInfo.isNotEmpty) {
      throw const FormatException('Expected HTTPS or a loopback HTTP endpoint');
    }
  }

  static String _randomId() {
    final r = Random.secure();
    return base64Url.encode(List.generate(18, (_) => r.nextInt(256)));
  }

  Future<AgentChannelBindingTableData?> _binding(String id) => (db.select(
    db.agentChannelBindingTable,
  )..where((b) => b.id.equals(id) & b.enabled.equals(true))).getSingleOrNull();
  Stream<List<AgentChannelBindingTableData>> bindings(String agent) =>
      (db.select(db.agentChannelBindingTable)..where(
            (b) =>
                b.agentId.equals(agent) &
                b.transport.isIn(['telegram', 'webhook']),
          ))
          .watch();
  Future<String> configure({
    required String agentId,
    required String sessionId,
    required String transport,
    required String secret,
    String? sender,
    String? chat,
    Uri? endpoint,
  }) async {
    if (agentId.isEmpty ||
        agentId.length > 512 ||
        sessionId.isEmpty ||
        secret.trim().isEmpty ||
        secret.length > 2048) {
      throw ArgumentError('Invalid channel binding');
    }
    if (transport == 'telegram') {
      if (!RegExp(r'^[1-9]\d{0,19}$').hasMatch(sender ?? '') ||
          !RegExp(r'^-?[1-9]\d{0,19}$').hasMatch(chat ?? '') ||
          !RegExp(r'^[1-9]\d*:[a-zA-Z0-9_-]+$').hasMatch(secret)) {
        throw const FormatException(
          'Invalid Telegram bot token, sender or chat',
        );
      }
    } else if (transport == 'webhook' && endpoint != null) {
      _checkEndpoint(endpoint);
      if (secret.length < 16) {
        throw const FormatException(
          'Use a signing secret of at least 16 characters',
        );
      }
    } else {
      throw const FormatException('Unknown channel transport');
    }
    final conversation =
        await (db.select(
              db.chatConversationTable,
            )..where((c) => c.id.equals(sessionId) & c.agentId.equals(agentId)))
            .getSingleOrNull();
    if (conversation == null) {
      throw StateError('Conversation does not belong to agent');
    }
    final grant =
        await (db.select(db.agentWorkspaceBindingTable)..where(
              (b) => b.agentId.equals(agentId) & b.sessionId.equals(sessionId),
            ))
            .getSingleOrNull();
    final id = _randomId(), ref = 'agent_channel_$id';
    final config = {
      'sender': sender,
      'chat': chat,
      'endpoint': endpoint?.toString(),
      'grant': grant?.grantVersion,
      'bot': transport == 'telegram' ? secret.split(':').first : null,
    };
    await vault.write(key: ref, value: secret);
    try {
      await db.transaction(() async {
        if (transport == 'telegram') {
          final others =
              await (db.select(db.agentChannelBindingTable)..where(
                    (b) =>
                        b.transport.equals('telegram') & b.enabled.equals(true),
                  ))
                  .get();
          for (final other in others) {
            final meta = jsonDecode(other.subject) as Map;
            if (meta['bot'] == config['bot'] &&
                meta['sender'] == sender &&
                meta['chat'] == chat) {
              throw StateError('Telegram sender and chat already bound');
            }
          }
        }
        await db
            .into(db.agentChannelBindingTable)
            .insert(
              AgentChannelBindingTableCompanion.insert(
                id: id,
                transport: transport,
                subject: jsonEncode(config),
                agentId: agentId,
                sessionId: sessionId,
                workspaceId: Value(grant?.workspaceId),
                credentialRef: ref,
              ),
            );
      });
    } catch (_) {
      await vault.delete(key: ref);
      rethrow;
    }
    return id;
  }

  Future<void> revoke(String agent, String id) async {
    final binding = await _binding(id);
    if (binding == null || binding.agentId != agent) {
      throw StateError('Channel unavailable');
    }
    await (db.update(db.agentChannelBindingTable)
          ..where((b) => b.id.equals(id)))
        .write(const AgentChannelBindingTableCompanion(enabled: Value(false)));
    await vault.delete(key: binding.credentialRef);
  }

  Future<void> _requireActive(AgentChannelBindingTableData b) async {
    final live = await _binding(b.id);
    final conversation =
        await (db.select(db.chatConversationTable)..where(
              (c) => c.id.equals(b.sessionId) & c.agentId.equals(b.agentId),
            ))
            .getSingleOrNull();
    final grant =
        await (db.select(db.agentWorkspaceBindingTable)..where(
              (g) =>
                  g.sessionId.equals(b.sessionId) & g.agentId.equals(b.agentId),
            ))
            .getSingleOrNull();
    if (conversation == null ||
        live == null ||
        live.subject != b.subject ||
        grant?.workspaceId != b.workspaceId ||
        grant?.grantVersion != (jsonDecode(b.subject) as Map)['grant']) {
      throw StateError('Channel binding changed');
    }
  }

  Future<String> _secret(AgentChannelBindingTableData b) async {
    final value = await vault.read(key: b.credentialRef);
    if (value == null || value.isEmpty) {
      throw StateError('Channel credential unavailable');
    }
    return value;
  }

  static Future<List<int>> _bounded(Stream<List<int>> input, int max) async {
    final out = <int>[];
    await for (final chunk in input) {
      if (out.length + chunk.length > max) {
        throw const FormatException('Channel payload too large');
      }
      out.addAll(chunk);
    }
    return out;
  }

  Future<Map> _post(
    Uri uri,
    Map body, {
    Map<String, String> headers = const {},
    bool webhook = false,
  }) async {
    try {
      final req = await _http.postUrl(uri);
      req.followRedirects = false;
      req.headers.contentType = ContentType.json;
      headers.forEach(req.headers.set);
      req.add(utf8.encode(jsonEncode(body)));
      final reply = await req.close().timeout(const Duration(seconds: 25));
      final data = await _bounded(
        reply.timeout(const Duration(seconds: 10)),
        1024 * 1024,
      );
      if (reply.statusCode < 200 || reply.statusCode >= 300) {
        throw HttpException('HTTP ${reply.statusCode}');
      }
      if (webhook) {
        if (reply.headers.contentType?.mimeType == 'application/json' &&
            data.isNotEmpty) {
          final body = jsonDecode(utf8.decode(data));
          if (body is Map) return body;
        }
        return {'id': reply.headers.value('x-request-id')};
      }
      return data.isEmpty ? {} : jsonDecode(utf8.decode(data)) as Map;
    } catch (_) {
      // Telegram embeds a token in its path. Propagating the original exception
      // or an endpoint-controlled error body could expose it to the journal.
      throw StateError('Channel HTTP request failed');
    }
  }

  Future<Object?> _bot(String token, String method, Map data) async {
    final reply = await _post(
      telegram.replace(pathSegments: ['bot$token', method]),
      data,
    );
    if (reply['ok'] != true) throw StateError('Telegram rejected the request');
    return reply['result'];
  }

  static String signature(
    String secret,
    String bindingId,
    String time,
    String key,
    List<int> bytes,
  ) => Hmac(
    sha256,
    utf8.encode(secret),
  ).convert([...utf8.encode('$bindingId\n$time\n$key\n'), ...bytes]).toString();
  static bool _equals(String? actual, String expected) {
    if (actual == null || actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < expected.length; i++) {
      diff |= actual.codeUnitAt(i) ^ expected.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> handleWebhook(HttpRequest req) async {
    final response = req.response;
    try {
      final segments = req.uri.pathSegments;
      if (req.method != 'POST' ||
          segments.length < 2 ||
          segments[segments.length - 2] != 'webhook') {
        response.statusCode = 404;
        return;
      }
      final binding = await _binding(segments.last);
      if (binding == null || binding.transport != 'webhook') {
        response.statusCode = 404;
        return;
      }
      final time = req.headers.value('x-gsmlg-timestamp') ?? '';
      final key = req.headers.value('idempotency-key') ?? '';
      final stamp = int.tryParse(time);
      if (!_key.hasMatch(key) ||
          stamp == null ||
          (now().millisecondsSinceEpoch ~/ 1000 - stamp).abs() > 300) {
        response.statusCode = 401;
        return;
      }
      final bytes = await _bounded(
        req.timeout(const Duration(seconds: 5)),
        16384,
      );
      final expected = signature(
        await _secret(binding),
        binding.id,
        time,
        key,
        bytes,
      );
      if (!_equals(req.headers.value('x-gsmlg-signature'), expected)) {
        response.statusCode = 401;
        return;
      }
      final payload = jsonDecode(utf8.decode(bytes));
      if (payload is! Map ||
          payload.length != 1 ||
          !{'status', 'list_workspace'}.contains(payload['op'])) {
        response.statusCode = 400;
        return;
      }
      final inserted = await db.transaction(() async {
        await _requireActive(binding);
        return _accept(binding, key, {
          'op': payload['op'],
        }, sha256.convert(bytes).toString());
      });
      response.statusCode = inserted ? 202 : 200;
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode({'accepted': true, 'duplicate': !inserted}));
    } on _ReviewLimit {
      response.statusCode = 429;
    } on _KeyConflict {
      response.statusCode = 409;
    } on FormatException {
      response.statusCode = 400;
    } on StateError {
      response.statusCode = 403;
    } on TimeoutException {
      response.statusCode = 408;
    } catch (_) {
      response.statusCode = 503;
    } finally {
      await response.close();
    }
  }

  Future<bool> _accept(
    AgentChannelBindingTableData b,
    String key,
    Map command,
    String hash,
  ) async {
    final id = '${b.id}/$key';
    final existing = await (db.select(
      db.agentChannelInboxTable,
    )..where((i) => i.id.equals(id))).getSingleOrNull();
    if (existing != null) {
      if (existing.contentHash != hash) throw const _KeyConflict();
      return false;
    }
    final review = command['op'] == 'list_workspace';
    if (review) {
      if (b.workspaceId == null) {
        throw StateError('A bound workspace is required');
      }
      final pending =
          await (db.select(db.agentChannelInboxTable)
                ..where(
                  (i) =>
                      i.channelId.equals(b.id) &
                      i.status.equals('awaitingReview') &
                      i.nextAt.isBiggerThanValue(now()),
                )
                ..limit(8))
              .get();
      if (pending.length >= 8) throw const _ReviewLimit();
    }
    await db
        .into(db.agentChannelInboxTable)
        .insert(
          AgentChannelInboxTableCompanion.insert(
            id: id,
            channelId: b.id,
            contentHash: hash,
            commandJson: jsonEncode(command),
            status: review ? 'awaitingReview' : 'accepted',
            nextAt: review ? now().add(const Duration(minutes: 15)) : now(),
          ),
        );
    return true;
  }

  void start() {
    if (_closed || _timer != null) return;
    void step() {
      unawaited(
        poll().catchError((Object e) {
          issues['poll'] = 'Channel polling unavailable';
        }),
      );
      unawaited(
        drain().catchError((Object e) {
          issues['inbox'] = 'Channel inbox unavailable';
        }),
      );
    }

    _timer = Timer.periodic(const Duration(seconds: 4), (_) => step());
    step();
  }

  Future<void> poll() =>
      _polling ??= _poll().whenComplete(() => _polling = null);
  Future<void> _poll() async {
    if (_closed) return;
    final bindings =
        await (db.select(db.agentChannelBindingTable)..where(
              (b) => b.transport.equals('telegram') & b.enabled.equals(true),
            ))
            .get();
    final groups = <String, List<AgentChannelBindingTableData>>{};
    for (final b in bindings) {
      final bot = (jsonDecode(b.subject) as Map)['bot'] as String;
      (groups[bot] ??= []).add(b);
    }
    await Future.wait(
      groups.values.map((group) async {
        try {
          final token = await _secret(group.first);
          final offset = group.map((b) => b.cursor).reduce(max);
          final updates =
              await _bot(token, 'getUpdates', {
                    'offset': offset,
                    'timeout': 10,
                    'limit': 32,
                    'allowed_updates': ['message', 'callback_query'],
                  })
                  as List;
          for (final update in updates.whereType<Map>()) {
            final updateId = update['update_id'];
            if (updateId is! int || updateId < offset) continue;
            await db.transaction(() async {
              final callback = update['callback_query'];
              final message = callback is Map
                  ? callback['message']
                  : update['message'];
              final sender = callback is Map
                  ? callback['from']
                  : message is Map
                  ? message['from']
                  : null;
              for (final b in group) {
                final subject = jsonDecode(b.subject) as Map;
                if (sender is Map &&
                    message is Map &&
                    message['chat'] is Map &&
                    sender['id'].toString() == subject['sender'] &&
                    message['chat']['id'].toString() == subject['chat']) {
                  Map<String, dynamic>? command;
                  if (callback is Map &&
                      callback['data'] is String &&
                      (callback['data'] as String).length <= 64) {
                    command = {
                      'op': 'approval',
                      'button': callback['data'],
                      'callback': callback['id'],
                    };
                  } else if (message['text'] == '/list_workspace' &&
                      b.workspaceId != null) {
                    command = {'op': 'list_workspace'};
                  } else if (message['text'] == '/status' ||
                      message['text'] == '/approvals') {
                    command = {
                      'op': message['text'] == '/status'
                          ? 'status'
                          : 'approvals',
                    };
                  }
                  if (command != null && await _binding(b.id) != null) {
                    try {
                      await _requireActive(b);
                      await _accept(
                        b,
                        'tg-$updateId',
                        command,
                        sha256
                            .convert(utf8.encode(jsonEncode(command)))
                            .toString(),
                      );
                    } on _ReviewLimit {
                      /* The existing pending requests remain visible locally. */
                    } on StateError {
                      /* Treat revoked grants as unauthorized inputs. */
                    }
                  }
                }
                await (db.update(db.agentChannelBindingTable)..where(
                      (t) =>
                          t.id.equals(b.id) &
                          t.cursor.isSmallerOrEqualValue(updateId),
                    ))
                    .write(
                      AgentChannelBindingTableCompanion(
                        cursor: Value(updateId + 1),
                      ),
                    );
              }
            });
          }
          for (final b in group) {
            issues.remove(b.id);
          }
        } catch (_) {
          for (final b in group) {
            issues[b.id] = 'Telegram polling failed';
          }
        }
      }),
    );
  }

  Future<List<({String id, String target, String tool, String arguments})>>
  _pending(AgentChannelBindingTableData b) async {
    final rows = await db
        .customSelect(
          """
      SELECT a.id, a.target_hash, i.tool_name, i.arguments
      FROM agent_approval_table a JOIN agent_run_table r ON r.run_id = a.run_id
      JOIN agent_invocation_table i ON i.run_id = a.run_id AND i.invocation_id = a.invocation_id
      WHERE a.status = 'pending' AND a.session_id = ? AND r.session_id = ?
        AND r.agent_id = ? AND r.status = 'active' AND r.stop_requested = 0
        AND i.owner_epoch = r.owner_epoch AND i.target_hash = a.target_hash
        AND i.tool_name IN ('read_file','list_files','search_files','read_artifact')
      ORDER BY a.expires_at LIMIT 5
      """,
          variables: [
            Variable.withString(b.sessionId),
            Variable.withString(b.sessionId),
            Variable.withString(b.agentId),
          ],
        )
        .get();
    return [
      for (final row in rows)
        (
          id: row.read<String>('id'),
          target: row.read<String>('target_hash'),
          tool: row.read<String>('tool_name'),
          arguments: row.read<String>('arguments'),
        ),
    ];
  }

  String _button(
    String token,
    AgentChannelBindingTableData b,
    String approval,
    String targetHash,
    bool allow,
  ) =>
      '${allow ? 'a' : 'd'}:${Hmac(sha256, utf8.encode(token)).convert(utf8.encode(jsonEncode([b.id, b.subject, b.agentId, b.sessionId, approval, targetHash, allow]))).toString().substring(0, 40)}';
  Future<Map> _result(
    AgentChannelBindingTableData b,
    Map command,
    String secret,
  ) async {
    await _requireActive(b);
    if (command['op'] == 'status') {
      final run =
          await (db.select(db.agentRunTable)
                ..where(
                  (r) =>
                      r.agentId.equals(b.agentId) &
                      r.sessionId.equals(b.sessionId),
                )
                ..orderBy([(r) => OrderingTerm.desc(r.sequence)])
                ..limit(1))
              .getSingleOrNull();
      return {
        'text': run == null
            ? 'No runs in this session.'
            : 'Run ${run.runId}: ${run.status}.',
      };
    }
    final approvals = await _pending(b);
    if (command['op'] == 'approvals') {
      return {
        'text': approvals.isEmpty
            ? 'No pending read checks.'
            : approvals
                  .asMap()
                  .entries
                  .map(
                    (e) =>
                        '${e.key + 1}. ${e.value.tool} ${String.fromCharCodes(e.value.arguments.runes.take(400))}',
                  )
                  .join('\n'),
        if (approvals.isNotEmpty)
          'reply_markup': {
            'inline_keyboard': [
              for (final (i, item) in approvals.indexed)
                [
                  for (final allow in [true, false])
                    {
                      'text': '${allow ? 'Allow' : 'Deny'} ${i + 1}',
                      'callback_data': _button(
                        secret,
                        b,
                        item.id,
                        item.target,
                        allow,
                      ),
                    },
                ],
            ],
          },
      };
    }
    for (final item in approvals) {
      for (final allow in [true, false]) {
        if (_equals(
          command['button'] as String?,
          _button(secret, b, item.id, item.target, allow),
        )) {
          final accepted = await journal.resolve(
            item.id,
            sessionId: b.sessionId,
            allow: allow,
          );
          if (accepted) {
            return {'text': 'Read check ${allow ? 'allowed' : 'denied'}.'};
          }
        }
      }
    }
    return {'text': 'This approval is no longer available.'};
  }

  Stream<List<AgentChannelInboxTableData>> pendingReads(String channel) =>
      (db.select(db.agentChannelInboxTable)..where(
            (i) =>
                i.channelId.equals(channel) & i.status.equals('awaitingReview'),
          ))
          .watch();

  /// Only the local Automation panel calls this method. Channel commands cannot
  /// confirm a pending request, change its destination, or choose a filesystem path.
  Future<void> reviewRead({
    required String id,
    required String agentId,
    required String sessionId,
    required bool allow,
  }) => db.transaction(() async {
    final row =
        await (db.select(db.agentChannelInboxTable)..where(
              (i) => i.id.equals(id) & i.status.equals('awaitingReview'),
            ))
            .getSingleOrNull();
    final binding = row == null ? null : await _binding(row.channelId);
    if (row == null ||
        binding == null ||
        binding.agentId != agentId ||
        binding.sessionId != sessionId ||
        jsonDecode(row.commandJson)['op'] != 'list_workspace') {
      throw StateError('Read request unavailable');
    }
    await _requireActive(binding);
    final update = db.update(db.agentChannelInboxTable)
      ..where((i) => i.id.equals(id) & i.status.equals('awaitingReview'));
    if (!row.nextAt.isAfter(now()) || !allow) {
      await update.write(
        AgentChannelInboxTableCompanion(
          status: Value(row.nextAt.isAfter(now()) ? 'denied' : 'expired'),
        ),
      );
      return;
    }
    final workspace = await workspaces.current(agentId, sessionId);
    if (workspace == null || workspace.id != binding.workspaceId) {
      throw StateError('Workspace grant changed');
    }
    final listing = await (await workspaces.openWorkspace(
      workspace,
    )).list('.', limit: 24);
    final names = [
      for (final entry in listing['entries'] as List)
        String.fromCharCodes((entry['name'] as String).runes.take(100)),
    ];
    await _requireActive(binding);
    await update.write(
      AgentChannelInboxTableCompanion(
        status: const Value('pending'),
        nextAt: Value(now()),
        resultJson: Value(
          jsonEncode({
            'requestId': id,
            'text': jsonEncode({
              'path': '.',
              'entries': names,
              'truncated': listing['truncated'],
            }),
          }),
        ),
      ),
    );
  });

  Future<void> _saveResult(
    AgentChannelInboxTableData row,
    AgentChannelBindingTableData b,
    String secret,
  ) => db.transaction(() async {
    final live = await (db.select(
      db.agentChannelInboxTable,
    )..where((i) => i.id.equals(row.id))).getSingle();
    if (live.resultJson != null) return;
    final command = jsonDecode(row.commandJson) as Map;
    if (command['op'] == 'list_workspace') {
      throw StateError('A reviewed result is required');
    }
    final result = await _result(b, command, secret);
    await (db.update(
      db.agentChannelInboxTable,
    )..where((i) => i.id.equals(row.id))).write(
      AgentChannelInboxTableCompanion(resultJson: Value(jsonEncode(result))),
    );
  });
  Future<void> drain() =>
      _draining ??= _drain().whenComplete(() => _draining = null);
  Future<void> _drain() async {
    if (_closed) return;
    await (db.update(db.agentChannelInboxTable)..where(
          (i) =>
              i.status.equals('awaitingReview') &
              i.nextAt.isSmallerOrEqualValue(now()),
        ))
        .write(const AgentChannelInboxTableCompanion(status: Value('expired')));
    final rows =
        await (db.select(db.agentChannelInboxTable)
              ..where(
                (i) =>
                    i.status.isIn(['accepted', 'pending', 'sending']) &
                    i.nextAt.isSmallerOrEqualValue(now()),
              )
              ..limit(64))
            .get();
    for (final row in rows) {
      final tries = row.attempts + 1;
      final claimed =
          await (db.update(db.agentChannelInboxTable)..where(
                (i) =>
                    i.id.equals(row.id) &
                    i.attempts.equals(row.attempts) &
                    i.status.isIn(['accepted', 'pending', 'sending']) &
                    i.nextAt.isSmallerOrEqualValue(now()),
              ))
              .write(
                AgentChannelInboxTableCompanion(
                  status: Value(tries > 5 ? 'failed' : 'sending'),
                  attempts: Value(tries > 5 ? row.attempts : tries),
                  nextAt: Value(now().add(const Duration(seconds: 60))),
                ),
              );
      if (claimed != 1 || tries > 5) continue;
      final update = db.update(db.agentChannelInboxTable)
        ..where(
          (i) =>
              i.id.equals(row.id) &
              i.status.equals('sending') &
              i.attempts.equals(tries),
        );
      try {
        final b = await _binding(row.channelId);
        if (b == null) {
          await update.write(
            const AgentChannelInboxTableCompanion(status: Value('revoked')),
          );
          continue;
        }
        final secret = await _secret(b);
        await _saveResult(row, b, secret);
        final current = await (db.select(
          db.agentChannelInboxTable,
        )..where((i) => i.id.equals(row.id))).getSingle();
        final payload = jsonDecode(current.resultJson!) as Map;
        final command = jsonDecode(row.commandJson) as Map;
        final remote = await _send(
          b,
          row.id,
          payload,
          secret,
          callback: command['callback'] as String?,
        );
        await update.write(
          AgentChannelInboxTableCompanion(
            status: const Value('delivered'),
            remoteId: Value(remote.isEmpty ? null : remote),
          ),
        );
      } catch (_) {
        await update.write(
          AgentChannelInboxTableCompanion(
            status: Value(tries >= 5 ? 'failed' : 'pending'),
            attempts: Value(tries),
            nextAt: Value(now().add(Duration(seconds: 5 << tries))),
          ),
        );
      }
    }
  }

  Future<String> _send(
    AgentChannelBindingTableData b,
    String key,
    Map payload,
    String secret, {
    String? callback,
  }) async {
    await _requireActive(b);
    final subject = jsonDecode(b.subject) as Map;
    if (b.transport == 'telegram') {
      if (callback != null) {
        await _bot(secret, 'answerCallbackQuery', {
          'callback_query_id': callback,
          'text': payload['text'],
        });
        return callback;
      }
      final result =
          await _bot(secret, 'sendMessage', {
                'chat_id': subject['chat'],
                ...payload,
              })
              as Map;
      return (result['message_id'] as int).toString();
    }
    final endpoint = Uri.parse(subject['endpoint'] as String);
    _checkEndpoint(endpoint);
    final time = (now().millisecondsSinceEpoch ~/ 1000).toString();
    final id = sha256.convert(utf8.encode(key)).toString();
    final body = {'bindingId': b.id, 'id': id, 'result': payload};
    final result = await _post(
      endpoint,
      body,
      webhook: true,
      headers: {
        'Idempotency-Key': id,
        'X-GSMLG-Timestamp': time,
        'X-GSMLG-Signature': signature(
          secret,
          b.id,
          time,
          id,
          utf8.encode(jsonEncode(body)),
        ),
      },
    );
    return String.fromCharCodes(
      (result['id']?.toString() ?? '').runes.take(160),
    );
  }

  Future<String> deliver(AgentDeliveryTableData delivery) async {
    final b = await _binding(delivery.channelId);
    if (b == null) throw StateError('Notification channel unavailable');
    final occurrence = await (db.select(
      db.agentOccurrenceTable,
    )..where((o) => o.id.equals(delivery.occurrenceId))).getSingle();
    final schedule = await (db.select(
      db.agentScheduleTable,
    )..where((s) => s.id.equals(occurrence.scheduleId))).getSingle();
    final config = jsonDecode(schedule.configJson) as Map;
    if (schedule.agentId != b.agentId ||
        schedule.workspaceId != b.workspaceId ||
        config['session'] != b.sessionId ||
        config['grant'] != (jsonDecode(b.subject) as Map)['grant']) {
      throw StateError('Notification target changed');
    }
    return _send(b, delivery.id, {
      'text': String.fromCharCodes(delivery.payload.runes.take(3500)),
    }, await _secret(b));
  }

  Future<void> close() async {
    _closed = true;
    _timer?.cancel();
    _http.close(force: true);
    await Future.wait([?_polling, ?_draining]);
  }
}

class _KeyConflict {
  const _KeyConflict();
}

class _ReviewLimit implements Exception {
  const _ReviewLimit();
}
