import 'dart:convert';

import 'package:app_database/app_database.dart';
import 'package:app_logging/app_logging.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:bloc/bloc.dart';
import 'package:cloudflare_dns/cloudflare_dns.dart' as cf;
import 'package:dio/dio.dart';
import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';
import 'package:route53/route53.dart' as r53;

import 'models/credentials_model.dart';
import 'models/dns_record_model.dart';

part 'record_event.dart';
part 'record_state.dart';

/// BLoC for managing DNS records within a zone.
///
/// Fetches credentials from the vault via the zone's linked service account.
class RecordBloc extends Bloc<RecordEvent, RecordState> {
  final VaultRepository vault;

  RecordBloc(this.vault) : super(const RecordInitial()) {
    on<RecordSync>(_onSync);
    on<RecordMutation>(_onMutation);
  }

  /// Retrieve credentials for a zone by reading the linked service account
  /// from the vault using key `service_account_<serviceAccountId>`.
  Future<String> _getApiKey(DnsZoneTableData zone) async {
    final key = 'service_account_${zone.serviceAccountId}';
    final apiKey = await vault.read(key: key);
    if (apiKey == null) {
      throw Exception(
        'No credentials found for service account. '
        'Please check Settings > Accounts.',
      );
    }
    return apiKey;
  }

  Future<Route53Credentials> _getRoute53Credentials(
      DnsZoneTableData zone) async {
    final apiKey = await _getApiKey(zone);
    final map = jsonDecode(apiKey) as Map<String, dynamic>;
    return Route53Credentials(
      accessKeyId: map['accessKeyId'] as String,
      secretAccessKey: map['secretAccessKey'] as String,
      region: map['region'] as String? ?? 'us-east-1',
    );
  }

  Future<CloudflareCredentials> _getCloudflareCredentials(
      DnsZoneTableData zone) async {
    final apiKey = await _getApiKey(zone);
    return CloudflareCredentials(apiToken: apiKey);
  }

  @visibleForTesting
  static Dio createRoute53Dio(Route53Credentials credentials) {
    final dio = Dio(BaseOptions(
      baseUrl: 'https://route53.amazonaws.com/2013-04-01',
      headers: {
        'Content-Type': 'application/xml',
      },
    ));
    dio.transformer = r53.XmlTransformer();
    dio.interceptors.add(r53.XmlRequestInterceptor());
    dio.interceptors.add(r53.AwsSigV4Interceptor(
      accessKeyId: credentials.accessKeyId,
      secretAccessKey: credentials.secretAccessKey,
      region: credentials.region,
      serviceName: 'route53',
    ));
    dio.interceptors.add(ApiCaptureInterceptor(category: 'route53'));
    return dio;
  }

  @visibleForTesting
  static Dio createCloudflareDio(CloudflareCredentials credentials) {
    return Dio(BaseOptions(
      baseUrl: 'https://api.cloudflare.com/client/v4',
      headers: {
        'Authorization': 'Bearer ${credentials.apiToken}',
        'Content-Type': 'application/json',
      },
    ))
      ..interceptors.add(ApiCaptureInterceptor(category: 'cloudflare_dns'));
  }

  cf.DnsRecordType _findCloudflareRecordType(String type) {
    return cf.DnsRecordType.values.firstWhere(
      (t) => t.toString() == type,
      orElse: () => throw Exception(
        'Unknown Cloudflare record type: $type. '
        'Available: ${cf.DnsRecordType.values.map((t) => t.toString()).join(", ")}',
      ),
    );
  }

  r53.RecordType _findRoute53RecordType(String type) {
    return r53.RecordType.values.firstWhere(
      (t) => t.toString() == type,
      orElse: () => throw Exception(
        'Unknown Route53 record type: $type. '
        'Available: ${r53.RecordType.values.map((t) => t.toString()).join(", ")}',
      ),
    );
  }

  // Reads and writes can overlap while switching routes. Only the latest
  // operation owns the visible list, even when two requests target one zone.
  int _generation = 0;

  Future<void> _onSync(RecordSync event, Emitter<RecordState> emit) async {
    final zone = event.zone;
    final generation = ++_generation;
    final existing = state.zone == zone
        ? switch (state) {
            RecordLoaded(:final records) => records,
            RecordLoading(:final records) => records,
            _ => null,
          }
        : null;
    emit(RecordLoading(zone, records: existing));
    try {
      final records = switch (zone.provider) {
        DnsProvider.route53 => await _readRoute53(zone, generation),
        DnsProvider.cloudflare => await _readCloudflare(zone, generation),
      };
      if (generation == _generation && !emit.isDone) {
        emit(RecordLoaded(zone: zone, records: records));
      }
    } catch (e) {
      if (generation == _generation && !emit.isDone) {
        emit(RecordFailure(zone: zone, error: e.toString()));
      }
    }
  }

  Future<List<DnsRecordModel>> _readRoute53(
    DnsZoneTableData zone,
    int generation,
  ) async {
    final credentials = await _getRoute53Credentials(zone);
    final dio = createRoute53Dio(credentials);
    try {
      final client = r53.Route53(dio).resourceRecordSets;
      String? name, identifier;
      r53.RecordType? type;
      final cursors = <(String, r53.RecordType, String?)>{};
      final sets = <(String, r53.RecordType, String?), r53.ResourceRecordSet>{};
      while (generation == _generation && !isClosed) {
        final response = await client.listResourceRecordSets(
          hostedZoneId: zone.zoneId,
          name: name,
          type: type,
          identifier: identifier,
        );
        for (final set in response.resourceRecordSets) {
          final key = (set.name, set.type, set.setIdentifier);
          final previous = sets[key];
          if (previous != null && jsonEncode(previous) != jsonEncode(set)) {
            throw StateError(
                'Route 53 records changed during pagination. Refresh this zone.');
          }
          sets[key] = set;
        }
        if (!response.isTruncated) break;
        name = response.nextRecordName;
        type = response.nextRecordType;
        identifier = response.nextRecordIdentifier;
        if (name == null ||
            name.isEmpty ||
            type == null ||
            !cursors.add((name, type, identifier))) {
          throw StateError('Incomplete Route 53 pagination cursor');
        }
      }
      return [
        for (final set in sets.values)
          for (final value in {
            for (final record in set.resourceRecords ?? <r53.ResourceRecord>[])
              record.value,
            if (set.aliasTarget != null) set.aliasTarget!.dnsName,
          })
            DnsRecordModel(
              name: set.name,
              type: set.type.toString(),
              content: value,
              ttl: set.ttl ?? 0,
              zoneId: zone.id,
              route53Set: set,
              originalContent: value,
            ),
      ];
    } finally {
      dio.close();
    }
  }

  Future<List<DnsRecordModel>> _readCloudflare(
    DnsZoneTableData zone,
    int generation,
  ) async {
    final credentials = await _getCloudflareCredentials(zone);
    final dio = createCloudflareDio(credentials);
    try {
      final client = cf.CloudflareDns(dio).dnsRecords;
      final records = <String, DnsRecordModel>{};
      for (var page = 1; generation == _generation && !isClosed; page++) {
        final response =
            await client.listDnsRecords(zoneId: zone.zoneId, page: page);
        if (!response.success) {
          throw StateError('Cloudflare DNS request failed');
        }
        final before = records.length;
        for (final r in response.result) {
          records[r.id] = DnsRecordModel(
            id: r.id,
            name: r.name,
            type: r.type.toString(),
            content: r.content,
            originalContent: r.content,
            ttl: r.ttl ?? 1,
            proxied: r.proxied,
            comment: r.comment,
            zoneId: zone.id,
          );
        }
        final info = response.resultInfo;
        final pages = info?.totalPages;
        final total = info?.totalCount;
        if (info?.page != null && info!.page != page) {
          throw StateError('Unexpected Cloudflare page number');
        }
        if (pages == 0 && page == 1 && records.isEmpty && (total ?? 0) == 0) {
          break;
        }
        if (pages != null && pages < page) {
          throw StateError('Invalid Cloudflare page count');
        }
        final done = pages != null
            ? page == pages
            : total != null
                ? records.length >= total
                : response.result.length < (info?.perPage ?? 100);
        if (done && (total == null || records.length >= total)) break;
        if (done || records.length == before) {
          throw StateError(
              'Incomplete Cloudflare DNS results. Refresh this zone.');
        }
      }
      return records.values.toList();
    } finally {
      dio.close();
    }
  }

  bool _canWrite(RecordLoaded current, RecordMutation event) {
    final record = event.record;
    if (event is RecordAdd) {
      return record.zoneId == null || record.zoneId == event.zone.id;
    }
    if (!record.editable || record.zoneId != event.zone.id) return false;
    return current.records.any((row) =>
        row.originalContent == record.originalContent &&
        (event.zone.provider == DnsProvider.route53
            ? row.route53Set != null &&
                identical(row.route53Set, record.route53Set)
            : row.id != null && row.id == record.id));
  }

  Future<void> _onMutation(
      RecordMutation event, Emitter<RecordState> emit) async {
    final zone = event.zone;
    final current = state;
    if (current is! RecordLoaded || current.zone != zone) return;
    if (!_canWrite(current, event)) {
      emit(RecordFailure(
          zone: zone,
          error: 'DNS records changed. Refresh this zone before editing.'));
      return;
    }
    final generation = ++_generation;
    emit(RecordLoading(zone, records: current.records));
    try {
      switch (zone.provider) {
        case DnsProvider.route53:
          final credentials = await _getRoute53Credentials(zone);
          if (generation != _generation || emit.isDone) return;
          final dio = createRoute53Dio(credentials);
          try {
            await r53.Route53(dio).resourceRecordSets.changeResourceRecordSets(
                  hostedZoneId: zone.zoneId,
                  body: r53.ChangeResourceRecordSetsRequest(
                    changeBatch:
                        r53.ChangeBatch(changes: _route53Changes(event)),
                  ),
                );
          } finally {
            dio.close();
          }
        case DnsProvider.cloudflare:
          final credentials = await _getCloudflareCredentials(zone);
          if (generation != _generation || emit.isDone) return;
          final dio = createCloudflareDio(credentials);
          try {
            await _changeCloudflare(cf.CloudflareDns(dio), event);
          } finally {
            dio.close();
          }
      }
      if (state.zone == zone && !isClosed && !emit.isDone) {
        await _onSync(RecordSync(zone), emit);
      }
    } catch (e) {
      if (generation == _generation && !emit.isDone) {
        emit(RecordFailure(zone: zone, error: e.toString()));
      }
    }
  }

  List<r53.Change> _route53Changes(RecordMutation event) {
    final record = event.record;
    final original = record.route53Set;
    final adding = event is RecordAdd;
    if (!adding &&
        (original == null ||
            original.name != record.name ||
            original.type.toString() != record.type)) {
      throw StateError(
          'A record set cannot change its name or type in the value editor.');
    }
    final values = <String>{
      if (!adding)
        for (final value in original!.resourceRecords!)
          if (value.value != record.originalContent) value.value,
      if (event is! RecordRemove) record.content,
    };
    return [
      // Route 53 validates the entire old set before applying this batch.
      // A concurrent change therefore fails without overwriting any sibling.
      if (!adding)
        r53.Change(
            action: r53.ChangeAction.delete, resourceRecordSet: original!),
      if (values.isNotEmpty)
        r53.Change(
          action: r53.ChangeAction.create,
          resourceRecordSet: r53.ResourceRecordSet(
            name: record.name,
            type: _findRoute53RecordType(record.type),
            ttl: event is RecordRemove ? original!.ttl : record.ttl,
            multiValueAnswer: original?.multiValueAnswer,
            resourceRecords: [
              for (final value in values) r53.ResourceRecord(value: value)
            ],
          ),
        ),
    ];
  }

  Future<void> _changeCloudflare(
      cf.CloudflareDns client, RecordMutation event) async {
    final records = client.dnsRecords;
    final id = event.zone.zoneId;
    final r = event.record;
    final success = switch (event) {
      RecordAdd() => (await records.createDnsRecord(
          zoneId: id,
          body: cf.CreateDnsRecordRequest(
            name: r.name,
            type: _findCloudflareRecordType(r.type),
            content: r.content,
            ttl: r.ttl,
            proxied: r.proxied ?? false,
            comment: r.comment,
          ),
        ))
            .success,
      RecordUpdate() => (await records.updateDnsRecord(
          zoneId: id,
          dnsRecordId: r.id!,
          body: cf.UpdateDnsRecordRequest(
            name: r.name,
            type: _findCloudflareRecordType(r.type),
            content: r.content,
            ttl: r.ttl,
            proxied: r.proxied,
            comment: r.comment,
          ),
        ))
            .success,
      RecordRemove() => (await records.deleteDnsRecord(
          zoneId: id,
          dnsRecordId: r.id!,
        ))
            .success,
    };
    if (!success) throw StateError('Cloudflare DNS change failed');
  }
}
