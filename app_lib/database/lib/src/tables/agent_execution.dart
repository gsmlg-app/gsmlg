import 'package:drift/drift.dart';

/// Immutable, session-scoped history prefixes shared by durable run requests.
class AgentRunHistoryTable extends Table {
  TextColumn get sessionId => text()();
  TextColumn get hash => text()();
  TextColumn get previousHash => text().nullable()();
  TextColumn get messageJson => text()();

  @override
  Set<Column> get primaryKey => {sessionId, hash};
}

/// Sequence is the submission order, including requests for a busy session.
class AgentRunTable extends Table {
  IntColumn get sequence => integer().autoIncrement()();
  TextColumn get goalId => text().nullable()();
  TextColumn get instanceId => text().nullable()();
  TextColumn get parentRunId => text().nullable()();
  TextColumn get runId => text().unique()();
  TextColumn get sessionId => text()();
  TextColumn get agentId => text()();
  TextColumn get requestHash => text()();
  TextColumn get requestJson => text()();
  TextColumn get status => text()();
  BoolColumn get stopRequested =>
      boolean().withDefault(const Constant(false))();
  IntColumn get ownerEpoch => integer().withDefault(const Constant(0))();
  IntColumn get revision => integer().withDefault(const Constant(0))();
}

class AgentRunEventTable extends Table {
  IntColumn get cursor => integer().autoIncrement()();
  TextColumn get runId => text().references(AgentRunTable, #runId)();
  IntColumn get revision => integer()();
  IntColumn get ownerEpoch => integer()();
  TextColumn get eventJson => text()();

  @override
  List<Set<Column>> get uniqueKeys => [
        {runId, revision}
      ];
}

class AgentInvocationTable extends Table {
  TextColumn get runId => text()();
  TextColumn get invocationId => text()();
  TextColumn get sessionId => text()();
  IntColumn get ownerEpoch => integer()();
  TextColumn get toolName => text()();
  TextColumn get arguments => text()();
  TextColumn get targetHash => text()();
  TextColumn get status => text()();
  TextColumn get receiptJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {runId, invocationId};
}

class AgentApprovalTable extends Table {
  TextColumn get id => text()();
  TextColumn get runId => text()();
  TextColumn get invocationId => text()();
  TextColumn get sessionId => text()();
  TextColumn get targetHash => text()();
  TextColumn get status => text()();
  DateTimeColumn get expiresAt => dateTime()();
  DateTimeColumn get consumedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {runId, invocationId}
      ];
}

class AgentGoalTable extends Table {
  TextColumn get id => text()();
  TextColumn get agentId => text()();
  TextColumn get sessionId => text()();
  TextColumn get workspaceId => text().nullable()();
  TextColumn get contractJson => text()();
  TextColumn get planJson => text()();
  TextColumn get budgetJson => text()();
  TextColumn get checksJson => text()();
  TextColumn get waitJson => text().nullable()();
  TextColumn get status => text()();
  TextColumn get activeRunId => text().nullable()();
  TextColumn get modelConfigJson => text()();
  IntColumn get revision => integer().withDefault(const Constant(0))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

class AgentCommandTable extends Table {
  IntColumn get sequence => integer().autoIncrement()();
  TextColumn get commandId => text().unique()();
  TextColumn get goalId => text()();
  TextColumn get appliedRunId => text().nullable()();
  TextColumn get caller => text()();
  TextColumn get kind => text()();
  TextColumn get payloadJson => text()();
  TextColumn get status => text()();
}

class AgentChildTable extends Table {
  TextColumn get id => text()();
  TextColumn get parentRunId => text()();
  TextColumn get rootRunId => text()();
  TextColumn get spawnId => text()();
  TextColumn get sessionId => text().unique()();
  TextColumn get agentId => text()();
  TextColumn get role => text()();
  TextColumn get prompt => text()();
  TextColumn get currentRunId => text()();
  IntColumn get depth => integer()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {parentRunId, spawnId}
      ];
}

/// Durable unlink queue for managed artifacts whose content rows were purged.
class AgentArtifactCleanupTable extends Table {
  TextColumn get id => text()();

  @override
  Set<Column> get primaryKey => {id};
}
