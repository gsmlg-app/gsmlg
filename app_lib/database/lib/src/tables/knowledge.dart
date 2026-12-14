import 'package:drift/drift.dart';

/// One immutable deployment/account binding. Credentials live in the vault.
@DataClassName('ReplicaRow')
class KnowledgeReplicas extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get bundle => text()();
  TextColumn get admin => text()();
  TextColumn get s3 => text()();
  TextColumn get fallbackAdmin => text().nullable()();
  TextColumn get fallbackS3 => text().nullable()();
  TextColumn get scope => text().nullable()();
  TextColumn get cursor => text().nullable()();
  TextColumn get baselineCursor => text().nullable()();
  IntColumn get pages => integer().withDefault(const Constant(0))();
  BoolColumn get rebuilding => boolean().withDefault(const Constant(true))();
  BoolColumn get paused => boolean().withDefault(const Constant(false))();
  BoolColumn get connected => boolean().withDefault(const Constant(true))();
  BoolColumn get caughtUp => boolean().withDefault(const Constant(false))();
  BoolColumn get s3Ready => boolean().withDefault(const Constant(false))();
  TextColumn get error => text().nullable()();
  DateTimeColumn get lastSync => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Incomplete inventory. Never interpreted as deletions before the final page.
@DataClassName('InventoryRow')
class KnowledgeInventory extends Table {
  TextColumn get replica => text()();
  TextColumn get path => text()();
  TextColumn get observation => text()();

  @override
  Set<Column> get primaryKey => {replica, path};
}

/// A conflict pins both sides here. Null hashes represent absence, never an
/// inferred delete from a missing physical file.
@DataClassName('KnowledgeRow')
class KnowledgeFiles extends Table {
  TextColumn get replica => text()();
  TextColumn get path => text()();
  IntColumn get seq => integer().withDefault(const Constant(0))();
  TextColumn get localHash => text().nullable()();
  IntColumn get localSize => integer().withDefault(const Constant(0))();
  TextColumn get baseRevision => text().nullable()();
  TextColumn get baseHash => text().nullable()();
  TextColumn get remoteRevision => text().nullable()();
  TextColumn get remoteHash => text().nullable()();
  IntColumn get remoteSize => integer().withDefault(const Constant(0))();
  BoolColumn get downloaded => boolean().withDefault(const Constant(false))();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();
  BoolColumn get conflict => boolean().withDefault(const Constant(false))();
  BoolColumn get unknownRemote =>
      boolean().withDefault(const Constant(false))();
  TextColumn get rejected => text().nullable()();
  TextColumn get moveFrom => text().nullable()();
  IntColumn get moveSeq => integer().nullable()();

  @override
  Set<Column> get primaryKey => {replica, path};
}

/// Only one immutable snapshot per path can be in flight.
@DataClassName('IntentRow')
class KnowledgeIntents extends Table {
  TextColumn get replica => text()();
  TextColumn get path => text()();
  TextColumn get requestId => text().unique()();
  IntColumn get seq => integer()();
  TextColumn get stageJson => text().nullable()();
  TextColumn get commitJson => text()();
  BoolColumn get sent => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {replica, path};
}

@DataClassName('ObservationRow')
class KnowledgeObservations extends Table {
  TextColumn get replica => text()();
  TextColumn get operationId => text()();
  BoolColumn get consumed => boolean().withDefault(const Constant(false))();
  TextColumn get receipt => text().nullable()();

  @override
  Set<Column> get primaryKey => {replica, operationId};
}
