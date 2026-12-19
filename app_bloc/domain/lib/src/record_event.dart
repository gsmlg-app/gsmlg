part of 'record_bloc.dart';

sealed class RecordEvent {
  const RecordEvent();
}

/// Load all DNS records for a zone.
final class RecordSync extends RecordEvent {
  final DnsZoneTableData zone;

  const RecordSync(this.zone);
}

sealed class RecordMutation extends RecordEvent {
  final DnsZoneTableData zone;
  final DnsRecordModel record;

  const RecordMutation({required this.zone, required this.record});
}

final class RecordAdd extends RecordMutation {
  const RecordAdd({required super.zone, required super.record});
}

final class RecordUpdate extends RecordMutation {
  const RecordUpdate({required super.zone, required super.record});
}

final class RecordRemove extends RecordMutation {
  const RecordRemove({required super.zone, required super.record});
}
