import 'package:drift/drift.dart';

/// Evidence-backed learning candidates, policy and versioned skill documents.
@TableIndex(name: 'agent_knowledge_kind', columns: {#agentId, #kind, #scope})
class AgentKnowledgeTable extends Table {
  TextColumn get agentId => text()();
  TextColumn get id => text()();
  TextColumn get kind => text()();
  TextColumn get scope => text()();
  IntColumn get revision => integer()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {agentId, id};
}
