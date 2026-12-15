import 'package:drift/drift.dart';

/// Drift table storing serialized `agent_runtime` [AgentState] per session.
///
/// Kept separate from [ChatConversationTable] so listing conversations does not
/// load serialized agent histories, while the agent runtime owns and persists
/// its canonical state per conversation/session.
class AgentSessionStateTable extends Table {
  /// Session ID matching `ChatConversationTable.id`.
  TextColumn get sessionId => text()();

  /// Legacy JSON-encoded `AgentState` or a header referencing numbered segments.
  TextColumn get stateJson => text()();

  /// Last update timestamp.
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {sessionId};
}

/// Immutable transcript segments. Segment zero is a snapshot, followed by
/// appends. The session head and its segments are committed atomically.
class AgentStateChunkTable extends Table {
  TextColumn get sessionId => text()();
  IntColumn get sequence => integer()();
  TextColumn get payload => text()();

  @override
  Set<Column> get primaryKey => {sessionId, sequence};
}
