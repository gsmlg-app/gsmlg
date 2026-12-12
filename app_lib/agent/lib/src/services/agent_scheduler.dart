import 'dart:async';
import 'dart:convert';

import 'package:app_database/app_database.dart';
import 'package:cron/cron.dart';
import 'package:crypto/crypto.dart';
import 'package:app_logging/app_logging.dart';
import 'package:drift/drift.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

import '../agent/run_coordinator.dart';
import 'invocation_journal.dart';
import 'workspace_tools.dart' show scheduleToolNames;
import '../models/message.dart';
import '../models/inference.dart';
import '../repositories/agent_repository.dart';
import 'agent_workspace_repository.dart';

/// The clock uses UTC instants for identities, including the two distinct
/// instants with the same wall time when daylight saving time ends.
class AgentScheduleClock {
  static bool _initialized = false;
  static tz.Location location(String name) {
    if (!_initialized) {
      zones.initializeTimeZones();
      _initialized = true;
    }
    return name == 'UTC' ? tz.UTC : tz.getLocation(name);
  }

  static DateTime nextCron(String expression, String zone, DateTime after) {
    final location = AgentScheduleClock.location(zone);
    final fields = expression.trim().split(RegExp(r'\s+'));
    if (fields.length != 5) {
      throw const FormatException('Cron requires five fields');
    }
    final schedule = Schedule.parse(expression.trim());
    if ([
      schedule.minutes,
      schedule.hours,
      schedule.days,
      schedule.months,
      schedule.weekdays,
    ].any((values) => values != null && values.isEmpty)) {
      throw const FormatException('Cron field has no valid values');
    }
    final utc = after.toUtc();
    var date = DateTime.utc(
      utc.year,
      utc.month,
      utc.day,
      utc.hour,
      utc.minute + 1,
    );
    final limit = DateTime.utc(utc.year + 5, utc.month, utc.day);
    final bothDaysRestricted =
        !fields[2].startsWith('*') && !fields[4].startsWith('*');
    while (date.isBefore(limit)) {
      final interval = location.lookupTimeZone(date.millisecondsSinceEpoch);
      final offset = interval.timeZone.offset;
      // Do calendar arithmetic in a fixed-offset interval. Re-evaluate at
      // the next transition so skipped and repeated local times stay exact.
      final wall = date.add(offset);
      final day = schedule.days!.contains(wall.day);
      final weekday = schedule.weekdays!.contains(wall.weekday);
      DateTime next;
      if (!schedule.months!.contains(wall.month)) {
        next = DateTime.utc(wall.year, wall.month + 1);
      } else if (!(bothDaysRestricted ? day || weekday : day && weekday)) {
        next = DateTime.utc(wall.year, wall.month, wall.day + 1);
      } else {
        next = DateTime.utc(wall.year, wall.month, wall.day + 1);
        for (final hour in schedule.hours!) {
          if (hour < wall.hour) continue;
          final minute = schedule.minutes!
              .where((m) => hour > wall.hour || m >= wall.minute)
              .firstOrNull;
          if (minute == null) continue;
          next = DateTime.utc(wall.year, wall.month, wall.day, hour, minute);
          break;
        }
      }
      final candidate = next.subtract(offset);
      if (!candidate.isAfter(date)) return date;
      date = candidate.millisecondsSinceEpoch < interval.end
          ? candidate
          : DateTime.fromMillisecondsSinceEpoch(interval.end, isUtc: true);
    }
    throw const FormatException(
      'No matching occurrence in the next five years',
    );
  }
}

typedef DeliverAgentNotification =
    Future<String> Function(AgentDeliveryTableData delivery);

class AgentScheduler {
  AgentScheduler(
    this.db,
    this.runs,
    this.workspaces, {
    DateTime Function()? now,
    this.deliver,
  }) : now = now ?? DateTime.now;
  final AppDatabase db;
  final RunCoordinator runs;
  final AgentWorkspaceRepository workspaces;
  final DateTime Function() now;
  DeliverAgentNotification? deliver;
  Timer? _clock;
  Future<void>? _ticking;
  bool _closed = false;

  void start() {
    if (_clock != null || _closed) return;
    _clock = Timer.periodic(const Duration(seconds: 15), (_) => _wake());
    _wake();
  }

  void _wake() {
    unawaited(
      tick().catchError((Object error, StackTrace trace) {
        AppLogger().e('Scheduled maintenance failed', error, trace);
      }),
    );
  }

  Future<void> configure({
    required String id,
    required String agentId,
    required String prompt,
    required String zone,
    required DateTime first,
    String? cron,
    Duration? interval,
    String? boundSession,
    bool reuseSession = false,
    bool heartbeat = false,
    bool localModelOnly = false,
    bool catchUp = true,
    bool overlap = false,
    int maxRetries = 0,
    Duration timeout = const Duration(minutes: 15),
    String? deliveryChannel,
    int? startHour,
    int? endHour,
  }) async {
    AgentScheduleClock.location(zone);
    if (cron != null) AgentScheduleClock.nextCron(cron, zone, first);
    if (prompt.trim().isEmpty ||
        (interval != null &&
            (interval < const Duration(minutes: 1) || cron != null)) ||
        (startHour == null) != (endHour == null) ||
        [startHour, endHour].whereType<int>().any((h) => h < 0 || h > 23) ||
        timeout < const Duration(seconds: 1) ||
        maxRetries < 0 ||
        maxRetries > 3 ||
        (reuseSession && boundSession == null)) {
      throw ArgumentError('Invalid scheduled task configuration');
    }
    await db.transaction(() async {
      final configuredAgent = await AgentRepository(db).get(agentId);
      if (localModelOnly &&
          configuredAgent?.config.inferenceMode != ChatInferenceMode.local) {
        throw StateError('Scheduled task requires an on-device model');
      }
      if (configuredAgent == null) {
        throw StateError('Agent unavailable');
      }
      final workspace = boundSession == null
          ? null
          : await workspaces.current(agentId, boundSession);
      final binding = boundSession == null
          ? null
          : await (db.select(db.agentWorkspaceBindingTable)..where(
                  (b) =>
                      b.agentId.equals(agentId) &
                      b.sessionId.equals(boundSession),
                ))
                .getSingleOrNull();
      final conversation = boundSession == null
          ? null
          : await (db.select(
              db.chatConversationTable,
            )..where((row) => row.id.equals(boundSession))).getSingleOrNull();
      if (boundSession != null &&
          (conversation != null && conversation.agentId != agentId ||
              conversation == null && (binding == null || reuseSession))) {
        throw StateError('Schedule requires a session belonging to this agent');
      }
      if (heartbeat && workspace == null) {
        throw StateError('Heartbeat requires a granted workspace');
      }
      await db
          .into(db.agentScheduleTable)
          .insert(
            AgentScheduleTableCompanion.insert(
              id: id,
              agentId: agentId,
              workspaceId: Value(workspace?.id),
              nextAt: Value(first.toUtc()),
              configJson: jsonEncode({
                'schemaVersion': 1,
                'prompt': prompt,
                'zone': zone,
                'cron': cron,
                'intervalSeconds': interval?.inSeconds,
                'session': boundSession,
                'reuse': reuseSession,
                'requiresConversation': conversation != null,
                'grant': binding?.grantVersion,
                'heartbeat': heartbeat,
                'localModelOnly': localModelOnly,
                'catchUp': catchUp,
                'overlap': overlap,
                'maxRetries': maxRetries,
                'startHour': startHour,
                'endHour': endHour,
                'timeoutSeconds': timeout.inSeconds,
                'channel': deliveryChannel,
              }),
            ),
          );
    });
  }

  Future<Map<String, dynamic>> applyApprovedTool(
    InvocationJournal journal, {
    required String runId,
    required String invocationId,
    required int epoch,
    required String agentId,
    required String sessionId,
    required String tool,
    required Map<String, dynamic> args,
  }) => db.transaction(() async {
    if (!scheduleToolNames.contains(tool)) {
      throw ArgumentError('Unknown scheduling operation');
    }
    await journal.checkOwner(runId, epoch);
    await journal.requireInvocationDispatch(runId, invocationId, tool, args);
    final run = await (db.select(
      db.agentRunTable,
    )..where((r) => r.runId.equals(runId))).getSingle();
    final agent = await AgentRepository(db).get(agentId);
    final grant = await workspaces.current(agentId, sessionId);
    if (run.sessionId != sessionId ||
        run.agentId != agentId ||
        grant == null ||
        agent == null ||
        !(agent.allowedTools?.contains(tool) ?? true)) {
      throw StateError('Schedule permission unavailable');
    }
    final authorization =
        await (db.update(db.agentApprovalTable)..where(
              (a) =>
                  a.runId.equals(runId) &
                  a.invocationId.equals(invocationId) &
                  a.sessionId.equals(sessionId) &
                  a.status.equals('allowed') &
                  a.consumedAt.isNotNull(),
            ))
            .write(const AgentApprovalTableCompanion(status: Value('applied')));
    if (authorization != 1) {
      throw StateError('A matching local approval is required');
    }
    if (tool == 'schedule_create') {
      final interval = args['intervalMinutes'];
      if (args.length != 1 ||
          interval is! int ||
          interval < 15 ||
          interval > 1440) {
        throw ArgumentError('Invalid monitoring interval');
      }
      final existing =
          await (db.select(db.agentScheduleTable)
                ..where((s) => s.agentId.equals(agentId) & s.nextAt.isNotNull())
                ..limit(8))
              .get();
      if (existing.length >= 8) {
        throw StateError('Agent monitoring schedule limit reached');
      }
      final id =
          'tool-schedule-${sha256.convert(utf8.encode(jsonEncode([runId, invocationId])))}';
      final cadence = Duration(minutes: interval);
      await configure(
        id: id,
        agentId: agentId,
        prompt: 'Inspect the read-only workspace checklist.',
        zone: 'UTC',
        first: now().toUtc().add(cadence),
        interval: cadence,
        boundSession: sessionId,
        heartbeat: true,
      );
      return {'id': id, 'enabled': true};
    }
    final id = args['id'];
    if (id is! String ||
        !id.startsWith('tool-schedule-') ||
        args.length != (tool == 'schedule_toggle' ? 2 : 1)) {
      throw ArgumentError('Invalid schedule target');
    }
    final row =
        await (db.select(db.agentScheduleTable)..where(
              (s) =>
                  s.id.equals(id) &
                  s.agentId.equals(agentId) &
                  s.workspaceId.equals(grant.id),
            ))
            .getSingleOrNull();
    final source =
        await (db.select(db.agentWorkspaceBindingTable)..where(
              (b) => b.agentId.equals(agentId) & b.sessionId.equals(sessionId),
            ))
            .getSingleOrNull();
    final config = row == null ? null : jsonDecode(row.configJson) as Map;
    if (source == null ||
        config?['session'] != sessionId ||
        config?['grant'] != source.grantVersion) {
      throw StateError('Schedule outside current workspace and session');
    }
    if (tool == 'schedule_delete') {
      await archive(id);
      return {'id': id, 'archived': true};
    }
    final enabled = args['enabled'];
    if (enabled is! bool) throw ArgumentError('Expected enabled');
    await toggle(id, enabled);
    return {'id': id, 'enabled': enabled};
  });

  Future<void> toggle(String id, bool enabled) async {
    final changed =
        await (db.update(db.agentScheduleTable)
              ..where((s) => s.id.equals(id) & s.nextAt.isNotNull()))
            .write(AgentScheduleTableCompanion(enabled: Value(enabled)));
    if (changed == 0) throw StateError('Schedule unavailable');
  }

  Future<void> archive(String id) async {
    await (db.update(
      db.agentScheduleTable,
    )..where((s) => s.id.equals(id))).write(
      const AgentScheduleTableCompanion(
        enabled: Value(false),
        nextAt: Value(null),
      ),
    );
  }

  Stream<List<AgentScheduleTableData>> schedules(String agentId) => (db.select(
    db.agentScheduleTable,
  )..where((s) => s.agentId.equals(agentId))).watch();

  Stream<List<QueryRow>> history(String scheduleId) => db
      .customSelect(
        'SELECT o.status,o.result_json,o.scheduled_at,d.status AS delivery,d.error '
        'FROM agent_occurrence_table o LEFT JOIN agent_delivery_table d ON d.occurrence_id=o.id '
        'WHERE o.schedule_id=? ORDER BY o.scheduled_at DESC LIMIT 20',
        variables: [Variable.withString(scheduleId)],
        readsFrom: {db.agentOccurrenceTable, db.agentDeliveryTable},
      )
      .watch();

  Future<void> tick() =>
      _ticking ??= _advance().whenComplete(() => _ticking = null);

  Future<void> _advance() async {
    if (_closed) return;
    await runs.start();
    final instant = now().toUtc();
    final pending = await (db.select(
      db.agentOccurrenceTable,
    )..where((o) => o.status.equals('running'))).get();
    for (final o in pending) {
      final run = await (db.select(
        db.agentRunTable,
      )..where((r) => r.runId.equals(o.runId))).getSingleOrNull();
      final schedule = await (db.select(
        db.agentScheduleTable,
      )..where((s) => s.id.equals(o.scheduleId))).getSingle();
      final config = jsonDecode(schedule.configJson) as Map;
      if (run == null) {
        await _settle(
          o,
          config,
          'attention',
          'Scheduled run is missing',
          instant,
        );
        continue;
      }
      if (['active', 'queued'].contains(run.status)) {
        final record = jsonDecode(o.resultJson!) as Map;
        if (instant.millisecondsSinceEpoch >= (record['deadline'] as int)) {
          await runs.stop(run.runId);
        }
        continue;
      }
      final event =
          await (db.select(db.agentRunEventTable)
                ..where((e) => e.runId.equals(run.runId))
                ..orderBy([(e) => OrderingTerm.desc(e.cursor)])
                ..limit(1))
              .getSingleOrNull();
      final last = event == null
          ? const {}
          : jsonDecode(event.eventJson) as Map;
      final answer = last['finalResponse']?['textOutput'] as String?;
      final failedCheck =
          await (db.select(db.agentInvocationTable)
                ..where(
                  (i) =>
                      i.runId.equals(run.runId) &
                      i.status.isIn([
                        'failed',
                        'cancelled',
                        'unknown',
                        'outcomeUnknown',
                      ]),
                )
                ..limit(1))
              .getSingleOrNull();
      final record = jsonDecode(o.resultJson!) as Map;
      final tries = record['retries'] as int? ?? 0;
      if (run.status == 'failed' &&
          !run.stopRequested &&
          tries < (config['maxRetries'] as int? ?? 0) &&
          instant.millisecondsSinceEpoch < (record['deadline'] as int) &&
          failedCheck == null) {
        // Only retry inference failures before any tool was invoked. A terminal
        // or indeterminate external action is never replayed by a schedule.
        final attemptedTool =
            await (db.select(db.agentInvocationTable)
                  ..where((i) => i.runId.equals(run.runId))
                  ..limit(1))
                .getSingleOrNull();
        if (attemptedTool == null) {
          await _retry(o, schedule, config, record, tries + 1, instant);
          continue;
        }
      }
      final healthy =
          failedCheck == null &&
          run.status == 'completed' &&
          (config['heartbeat'] != true || answer?.trim() == 'HEARTBEAT_OK');
      await _settle(
        o,
        config,
        healthy ? 'completed' : 'attention',
        failedCheck == null
            ? answer ?? run.status
            : 'Check ${failedCheck.toolName} ended ${failedCheck.status}.',
        instant,
      );
    }
    final due =
        await (db.select(db.agentScheduleTable)..where(
              (s) =>
                  s.enabled.equals(true) &
                  s.nextAt.isSmallerOrEqualValue(instant),
            ))
            .get();
    for (final schedule in due) {
      await _claim(schedule, instant);
    }
    await _deliver(instant);
  }

  Future<void> _claim(AgentScheduleTableData schedule, DateTime instant) async {
    final c = jsonDecode(schedule.configJson) as Map;
    final due = schedule.nextAt!.toUtc();
    final id = '${schedule.id}:${due.millisecondsSinceEpoch}';
    final runId = 'scheduled:$id';
    final session = c['reuse'] == true
        ? c['session'] as String
        : '$runId:session';
    await db.transaction(() async {
      final next = c['cron'] != null
          ? AgentScheduleClock.nextCron(c['cron'], c['zone'], instant)
          : c['intervalSeconds'] == null
          ? null
          : due.add(
              Duration(
                seconds:
                    (instant.difference(due).inSeconds ~/
                            (c['intervalSeconds'] as int) +
                        1) *
                    (c['intervalSeconds'] as int),
              ),
            );
      final changed =
          await (db.update(db.agentScheduleTable)..where(
                (s) =>
                    s.id.equals(schedule.id) &
                    s.enabled.equals(true) &
                    s.nextAt.equals(due),
              ))
              .write(
                AgentScheduleTableCompanion(
                  nextAt: Value(next),
                  enabled: Value(next != null),
                ),
              );
      if (changed == 0) return;
      final previous =
          await (db.select(db.agentOccurrenceTable)
                ..where(
                  (o) =>
                      o.scheduleId.equals(schedule.id) &
                      o.status.equals('running'),
                )
                ..limit(1))
              .getSingleOrNull();
      final start = c['startHour'] as int?, end = c['endHour'] as int?;
      final hour = tz.TZDateTime.from(
        instant,
        AgentScheduleClock.location(c['zone']),
      ).hour;
      final outside =
          start != null &&
          end != null &&
          (start < end
              ? hour < start || hour >= end
              : hour < start && hour >= end);
      final skipped =
          outside ||
          (c['catchUp'] == false &&
              instant.difference(due) >= const Duration(minutes: 1)) ||
          (c['overlap'] == false && previous != null);
      final occurrence = await db
          .into(db.agentOccurrenceTable)
          .insertReturning(
            AgentOccurrenceTableCompanion.insert(
              id: id,
              scheduleId: schedule.id,
              scheduledAt: due,
              runId: runId,
              status: skipped ? 'skipped' : 'running',
              resultJson: Value(
                jsonEncode({
                  'deadline': instant
                      .add(Duration(seconds: c['timeoutSeconds'] as int))
                      .millisecondsSinceEpoch,
                }),
              ),
            ),
          );
      if (skipped) return;
      await _launch(occurrence, schedule, c, session, instant, retry: false);
    });
    runs.dispatch(session);
  }

  Future<void> _retry(
    AgentOccurrenceTableData occurrence,
    AgentScheduleTableData schedule,
    Map config,
    Map record,
    int attempt,
    DateTime instant,
  ) async {
    final session = config['reuse'] == true
        ? config['session'] as String
        : 'scheduled:${occurrence.id}:session';
    await db.transaction(() async {
      final runId = 'scheduled:${occurrence.id}:retry:$attempt';
      final updated =
          await (db.update(db.agentOccurrenceTable)..where(
                (o) =>
                    o.id.equals(occurrence.id) &
                    o.runId.equals(occurrence.runId) &
                    o.status.equals('running'),
              ))
              .write(
                AgentOccurrenceTableCompanion(
                  runId: Value(runId),
                  resultJson: Value(
                    jsonEncode({...record, 'retries': attempt}),
                  ),
                ),
              );
      if (updated == 0) return;
      await _launch(
        occurrence.copyWith(runId: runId),
        schedule,
        config,
        session,
        instant,
        retry: true,
      );
    });
    runs.dispatch(session);
  }

  Future<void> _launch(
    AgentOccurrenceTableData occurrence,
    AgentScheduleTableData schedule,
    Map c,
    String session,
    DateTime instant, {
    required bool retry,
  }) async {
    final id = occurrence.id;
    final runId = occurrence.runId;
    final due = occurrence.scheduledAt;
    final agent = await AgentRepository(db).get(schedule.agentId);
    String? issue;
    final workspace = c['session'] == null
        ? null
        : await workspaces.current(schedule.agentId, c['session']);
    final grant = c['session'] == null
        ? null
        : await (db.select(db.agentWorkspaceBindingTable)..where(
                (b) =>
                    b.agentId.equals(schedule.agentId) &
                    b.sessionId.equals(c['session']),
              ))
              .getSingleOrNull();
    if (agent == null) issue = 'Agent was removed';
    if (c['requiresConversation'] == true || c['reuse'] == true) {
      final conversation =
          await (db.select(db.chatConversationTable)..where(
                (s) =>
                    s.id.equals(c['session'] as String) &
                    s.agentId.equals(schedule.agentId),
              ))
              .getSingleOrNull();
      if (conversation == null) {
        issue = 'Scheduled conversation is no longer available';
      }
    }
    if (c['localModelOnly'] == true &&
        agent?.config.inferenceMode != ChatInferenceMode.local) {
      issue = 'Configured on-device model is unavailable';
    }
    if (workspace?.id != schedule.workspaceId ||
        grant?.grantVersion != c['grant']) {
      issue = 'Workspace grant changed';
    }
    if (retry && grant != null && c['reuse'] != true) {
      final copied =
          await (db.select(db.agentWorkspaceBindingTable)..where(
                (b) =>
                    b.sessionId.equals(session) &
                    b.agentId.equals(schedule.agentId),
              ))
              .getSingleOrNull();
      if (copied?.workspaceId != grant.workspaceId ||
          copied?.grantVersion != grant.grantVersion) {
        issue = 'Scheduled workspace grant changed';
      }
    }
    var prompt = c['prompt'] as String;
    if (issue == null && c['heartbeat'] == true) {
      try {
        final file = await (await workspaces.openWorkspace(
          workspace!,
        )).read('HEARTBEAT.md');
        prompt += '\n${file['content']}';
      } catch (error) {
        issue = error.toString();
      }
    }
    if (issue != null) {
      await _settle(occurrence, c, 'attention', issue, instant);
      return;
    }
    if (grant != null && c['reuse'] != true && !retry) {
      await db
          .into(db.agentWorkspaceBindingTable)
          .insert(
            AgentWorkspaceBindingTableCompanion.insert(
              sessionId: session,
              agentId: agent!.id,
              workspaceId: grant.workspaceId,
              grantVersion: grant.grantVersion,
            ),
          );
    }
    // Background monitors may read their workspace. They cannot authorize
    // command execution, network tools or writes through schedule text.
    await runs.submit(
      deferDispatch: true,
      runId: runId,
      sessionId: session,
      internalOwner: c['reuse'] == true
          ? null
          : (c['session'] as String? ?? ''),
      agentId: agent!.id,
      modelConfig: c['localModelOnly'] == true
          ? agent.config.copyWith(
              fallbackTargets: const [],
              allowFallbackToCloud: false,
              allowFallbackToLocal: false,
            )
          : agent.config,
      historyMessages: [
        if (agent.instructions?.trim().isNotEmpty ?? false)
          SystemMessage(
            id: '$runId:instructions',
            conversationId: session,
            timestamp: due,
            content: agent.instructions!,
          ),
        if (c['heartbeat'] == true)
          SystemMessage(
            id: '$id:monitor',
            conversationId: session,
            timestamp: due,
            content:
                'Return exactly HEARTBEAT_OK when all checks pass. Report failed or incomplete checks.',
          ),
      ],
      userPrompt: prompt,
      maxTurns: 8,
      allowedTools: {
        if (c['localModelOnly'] != true)
          for (final tool in ['read_file', 'list_files', 'search_files'])
            if (agent.allowedTools?.contains(tool) ?? true) tool,
      },
    );
  }

  Future<void> _settle(
    AgentOccurrenceTableData occurrence,
    Map config,
    String status,
    String result,
    DateTime instant,
  ) => db.transaction(() async {
    final written =
        await (db.update(db.agentOccurrenceTable)..where(
              (o) =>
                  o.id.equals(occurrence.id) &
                  o.runId.equals(occurrence.runId) &
                  o.status.equals('running'),
            ))
            .write(
              AgentOccurrenceTableCompanion(
                status: Value(status),
                resultJson: Value(jsonEncode({'result': result})),
              ),
            );
    if (written == 1 && config['reuse'] != true && config['grant'] != null) {
      await (db.delete(db.agentWorkspaceBindingTable)..where(
            (b) =>
                b.sessionId.equals('scheduled:${occurrence.id}:session') &
                b.grantVersion.equals(config['grant'] as String),
          ))
          .go();
    }
    if (written == 1 &&
        (status == 'attention' || config['heartbeat'] != true) &&
        config['channel'] != null) {
      await db
          .into(db.agentDeliveryTable)
          .insert(
            AgentDeliveryTableCompanion.insert(
              id: 'delivery:${occurrence.id}',
              occurrenceId: occurrence.id,
              channelId: config['channel'],
              payload: result,
              status: 'pending',
              nextAt: instant,
            ),
          );
    }
  });

  Future<void> _deliver(DateTime instant) async {
    final send = deliver;
    if (send == null) return;
    final outbox =
        await (db.select(db.agentDeliveryTable)..where(
              (d) =>
                  d.status.isIn(['pending', 'sending']) &
                  d.nextAt.isSmallerOrEqualValue(instant),
            ))
            .get();
    for (final delivery in outbox) {
      final attempts = delivery.attempts + 1;
      final claimed =
          await (db.update(db.agentDeliveryTable)..where(
                (d) =>
                    d.id.equals(delivery.id) &
                    d.attempts.equals(delivery.attempts) &
                    d.status.isIn(['pending', 'sending']) &
                    d.nextAt.isSmallerOrEqualValue(instant),
              ))
              .write(
                AgentDeliveryTableCompanion(
                  status: Value(attempts > 5 ? 'failed' : 'sending'),
                  attempts: Value(attempts > 5 ? delivery.attempts : attempts),
                  nextAt: Value(instant.add(const Duration(seconds: 60))),
                ),
              );
      if (claimed != 1 || attempts > 5) continue;
      final update = db.update(db.agentDeliveryTable)
        ..where(
          (d) =>
              d.id.equals(delivery.id) &
              d.status.equals('sending') &
              d.attempts.equals(attempts),
        );
      try {
        final remote = await send(
          delivery,
        ).timeout(const Duration(seconds: 30));
        await update.write(
          AgentDeliveryTableCompanion(
            status: const Value('delivered'),
            attempts: Value(attempts),
            remoteId: Value(remote.isEmpty ? null : remote),
            error: const Value(null),
          ),
        );
      } catch (error) {
        await update.write(
          AgentDeliveryTableCompanion(
            status: Value(attempts >= 5 ? 'failed' : 'pending'),
            attempts: Value(attempts),
            error: Value(error.toString()),
            nextAt: Value(instant.add(Duration(seconds: 5 << attempts))),
          ),
        );
      }
    }
  }

  Future<void> close() async {
    _closed = true;
    _clock?.cancel();
    await _ticking;
  }
}
