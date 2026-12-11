import 'package:drift/drift.dart';

class AgentScheduleTable extends Table {
  TextColumn get id => text()();
  TextColumn get agentId => text()();
  TextColumn get workspaceId => text().nullable()();
  TextColumn get configJson => text()();
  DateTimeColumn get nextAt => dateTime().nullable()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  @override
  Set<Column> get primaryKey => {id};
}

class AgentOccurrenceTable extends Table {
  TextColumn get id => text()();
  TextColumn get scheduleId => text().references(AgentScheduleTable, #id)();
  DateTimeColumn get scheduledAt => dateTime()();
  TextColumn get runId => text().unique()();
  TextColumn get status => text()();
  TextColumn get resultJson => text().nullable()();
  @override
  Set<Column> get primaryKey => {id};
  @override
  List<Set<Column>> get uniqueKeys => [{scheduleId, scheduledAt}];
}

class AgentDeliveryTable extends Table {
  TextColumn get id => text()();
  TextColumn get occurrenceId => text().references(AgentOccurrenceTable, #id)();
  TextColumn get channelId => text()();
  TextColumn get payload => text()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get status => text()();
  DateTimeColumn get nextAt => dateTime()();
  TextColumn get remoteId => text().nullable()();
  TextColumn get error => text().nullable()();
  @override
  Set<Column> get primaryKey => {id};
  @override
  List<Set<Column>> get uniqueKeys => [{occurrenceId, channelId}];
}

class AgentChannelBindingTable extends Table {
  TextColumn get id => text()();
  TextColumn get transport => text()();
  TextColumn get subject => text()();
  TextColumn get agentId => text()();
  TextColumn get sessionId => text()();
  TextColumn get workspaceId => text().nullable()();
  TextColumn get credentialRef => text()();
  IntColumn get cursor => integer().withDefault(const Constant(0))();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  @override
  Set<Column> get primaryKey => {id};
}
