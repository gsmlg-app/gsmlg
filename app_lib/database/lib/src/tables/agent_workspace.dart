import 'package:drift/drift.dart';

/// A user-selected project on an execution host. Roots and cwd are canonical
/// paths on that host. Additional roots are explicitly granted by the user.
class AgentWorkspaceTable extends Table {
  TextColumn get id => text()();
  TextColumn get hostId => text()();
  TextColumn get rootPath => text()();
  BlobColumn get securityBookmark => blob().nullable()();
  TextColumn get cwd => text()();
  TextColumn get allowedRootsJson => text().withDefault(const Constant('[]'))();
  IntColumn get revision => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {id};
}

class AgentWorkspaceBindingTable extends Table {
  TextColumn get sessionId => text()();
  TextColumn get agentId => text()();
  TextColumn get workspaceId => text().references(AgentWorkspaceTable, #id)();
  TextColumn get grantVersion => text()();
  BoolColumn get retainSessionJobs =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {sessionId, agentId};
}

class AgentArtifactTable extends Table {
  TextColumn get id => text()();
  TextColumn get agentId => text()();
  TextColumn get sessionId => text()();
  TextColumn get workspaceId => text()();
  TextColumn get hostId => text()();
  TextColumn get runId => text()();
  TextColumn get taskId => text().nullable()();
  TextColumn get invocationId => text()();
  TextColumn get name => text()();
  TextColumn get mediaType => text()();
  IntColumn get sizeBytes => integer()();
  TextColumn get contentHash => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

/// A persistent job is attached to an agent, workspace and conversation.
/// PID alone is never an identity or permission to deliver a signal.
class AgentShellJobTable extends Table {
  TextColumn get id => text()();
  TextColumn get agentId => text()();
  TextColumn get sessionId => text()();
  TextColumn get workspaceId => text()();
  TextColumn get grantVersion => text()();
  TextColumn get hostId => text()();
  TextColumn get runId => text()();
  TextColumn get taskId => text().nullable()();
  TextColumn get invocationId => text()();
  TextColumn get lifetime => text()();
  TextColumn get command => text()();
  TextColumn get cwd => text()();
  TextColumn get status => text()();
  IntColumn get exitCode => integer().nullable()();
  TextColumn get failure => text().nullable()();
  DateTimeColumn get startedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get finishedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
  @override
  List<Set<Column>> get uniqueKeys => [
        {runId, invocationId}
      ];
}

class AgentShellLogTable extends Table {
  IntColumn get cursor => integer().autoIncrement()();
  TextColumn get jobId => text().references(AgentShellJobTable, #id)();
  TextColumn get channel => text()();
  BlobColumn get bytes => blob()();
}
