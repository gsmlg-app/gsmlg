import 'dart:convert';

import 'package:agent_runtime/agent_runtime.dart';

import 'agent_session_store.dart';

/// One writer per run. Call inside the run's ordered write queue. Only
/// advance the committed prefix after the store acknowledges the transaction.
class SessionCheckpointWriter {
  SessionCheckpointWriter(
    this.store,
    this.state,
    SessionSnapshot? snapshot, {
    AgentMetrics? metrics,
  }) : metrics = metrics ?? AgentMetrics(),
       _revision = snapshot?.revision,
       _chunks = snapshot?.chunks {
    if ((_chunks ?? 0) > 0) {
      _messages.addAll(state.history.messages);
      _usages.addAll(state.usages);
    }
  }

  static const snapshotInterval = 32;
  final AgentMetrics metrics;
  final AgentSessionStore store;
  final AgentState state;
  String? _revision;
  int? _chunks;
  final _messages = <LLMMessage>[];
  final _usages = <ModelUsage>[];

  static bool _isPrefix<T>(List<T> previous, List<T> current) {
    if (previous.length > current.length) return false;
    for (var i = 0; i < previous.length; i++) {
      if (!identical(previous[i], current[i])) return false;
    }
    return true;
  }

  Future<void> save({Map<String, dynamic>? contextCheckpoint}) async {
    final encode = Stopwatch()..start();
    final chunks = _chunks;
    final header = state.header();
    if (contextCheckpoint != null) {
      header['metadata'] = {
        ...state.metadata,
        'contextCheckpoint': contextCheckpoint,
      };
    }
    if (chunks == null) {
      final full = jsonEncode({...state.toJson(), ...header});
      metrics.add('snapshot_full');
      metrics.add('state_code_units', full.length);
      metrics.record('state_encode', encode);
      await metrics.measure(
        'state_commit',
        () => store.saveAgentState(state.sessionId, full),
      );
      return;
    }
    final messages = state.history.messages;
    final changed =
        messages.length != _messages.length ||
        state.usages.length != _usages.length;
    final replace =
        chunks == 0 ||
        (changed && chunks >= snapshotInterval) ||
        !_isPrefix(_messages, messages) ||
        !_isPrefix(_usages, state.usages);
    // Capture the exact suffix encoded before the asynchronous commit.
    final addedMessages = messages.sublist(replace ? 0 : _messages.length);
    final addedUsages = state.usages.sublist(replace ? 0 : _usages.length);
    final payload = replace || changed
        ? jsonEncode({
            'messages': [for (final m in addedMessages) m.toJson()],
            'usages': [for (final u in addedUsages) u.toJson()],
          })
        : null;
    final index = replace ? 0 : chunks;
    final encoded = jsonEncode(header);
    metrics.add(
      replace
          ? 'snapshot_full'
          : payload == null
          ? 'snapshot_head'
          : 'snapshot_append',
    );
    metrics.add('state_code_units', encoded.length + (payload?.length ?? 0));
    metrics.record('state_encode', encode);
    _revision = await metrics.measure(
      'state_commit',
      () => (store as IncrementalSessionStore).commitDelta(state.sessionId, (
        expectedRevision: _revision,
        index: index,
        header: encoded,
        payload: payload,
      )),
    );
    if (replace) {
      _messages.clear();
      _usages.clear();
    }
    _chunks = index + (payload == null ? 0 : 1);
    _messages.addAll(addedMessages);
    _usages.addAll(addedUsages);
  }
}
