import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_database/app_database.dart';
import 'package:app_secure_storage/app_secure_storage.dart';
import 'package:domain_bloc/domain_bloc.dart';
import 'package:mocktail/mocktail.dart' show Fake;
import 'package:test/test.dart';

class _Vault extends Fake implements VaultRepository {
  @override
  Future<String?> read({required String key}) async =>
      jsonEncode({'accessKeyId': 'fixture', 'secretAccessKey': 'fixture'});
}

// Keep the real API clients, pagination parameters and XML transformations.
class _Loopback extends Fake implements HttpClient {
  _Loopback(this.client, this.port);
  final HttpClient client;
  final int port;

  @override
  set idleTimeout(Duration _) {}
  @override
  set connectionTimeout(Duration? _) {}
  @override
  Future<HttpClientRequest> openUrl(String method, Uri uri) => client.openUrl(
      method, uri.replace(scheme: 'http', host: '127.0.0.1', port: port));
  @override
  void close({bool force = false}) {}
}

class _Records extends RecordBloc {
  _Records() : super(_Vault());
  final pending = <RecordEvent, Completer<void>>{};

  Future<void> dispatch(RecordEvent event) {
    final done = pending[event] = Completer<void>();
    add(event);
    return done.future.timeout(const Duration(seconds: 5));
  }

  @override
  void onDone(RecordEvent event, [Object? error, StackTrace? stackTrace]) {
    super.onDone(event, error, stackTrace);
    pending.remove(event)?.complete();
  }

  Future<RecordLoaded> load(DnsZoneTableData zone) async {
    await dispatch(RecordSync(zone));
    expect(state, isA<RecordLoaded>(), reason: state.toString());
    return state as RecordLoaded;
  }
}

DnsZoneTableData _zone(int id, [DnsProvider provider = DnsProvider.route53]) =>
    DnsZoneTableData(
      id: id,
      provider: provider,
      zoneId: 'Z$id',
      zoneName: 'example$id.invalid.',
      serviceAccountId: id,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

String _set(String name, List<int> values, {String policy = ''}) =>
    '<ResourceRecordSet><Name>$name</Name><Type>A</Type>$policy<TTL>300</TTL>'
    '<ResourceRecords>${values.map((i) => '<ResourceRecord><Value>192.0.2.$i</Value></ResourceRecord>').join()}'
    '</ResourceRecords></ResourceRecordSet>';

String _page(String sets, {String? cursor}) =>
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<ListResourceRecordSetsResponse xmlns="https://route53.amazonaws.com/doc/2013-04-01/">'
    '<ResourceRecordSets>$sets</ResourceRecordSets>'
    '<IsTruncated>${cursor != null}</IsTruncated>${cursor ?? ''}<MaxItems>300</MaxItems>'
    '</ListResourceRecordSetsResponse>';

const _updated = '<?xml version="1.0" encoding="UTF-8"?>'
    '<ChangeResourceRecordSetsResponse><ChangeInfo>'
    '<Id>change-1</Id><Status>PENDING</Status><SubmittedAt>2026-12-17T00:00:00Z</SubmittedAt>'
    '</ChangeInfo></ChangeResourceRecordSetsResponse>';

Map<String, Object> _cfRecord(int number) => {
      'id': 'record$number',
      'name': 'www$number.example.invalid',
      'type': 'A',
      'content': '192.0.2.$number',
      'ttl': 300,
    };

Map<String, Object> _cfPage(int page, List<int> ids,
        {int pages = 2, int? total}) =>
    {
      'success': true,
      'errors': [],
      'messages': [],
      'result': ids.map(_cfRecord).toList(),
      'result_info': {
        'page': page,
        'per_page': 2,
        'total_pages': pages,
        if (total != null) 'total_count': total,
      },
    };

typedef _Request = ({Uri uri, String method, String body});

Future<void> _run(
  FutureOr<Object> Function(_Request) reply,
  Future<void> Function(_Records, List<_Request>) verify,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final http = HttpClient()..findProxy = (_) => 'DIRECT';
  final requests = <_Request>[];
  server.listen((request) async {
    final capture = (
      uri: request.uri,
      method: request.method,
      body: await utf8.decoder.bind(request).join(),
    );
    requests.add(capture);
    final result = await reply(capture);
    final response = request.response;
    if (result is int) {
      response.statusCode = result;
    } else if (result is String) {
      response.headers.contentType =
          ContentType('application', 'xml', charset: 'utf-8');
      response.write(result);
    } else {
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode(result));
    }
    await response.close();
  });
  try {
    await HttpOverrides.runZoned(() async {
      final bloc = _Records();
      try {
        await verify(bloc, requests);
      } finally {
        await bloc.close();
      }
    }, createHttpClient: (_) => _Loopback(http, server.port));
  } finally {
    http.close(force: true);
    await server.close(force: true);
  }
}

void main() {
  const name = 'www.example1.invalid.';
  final zone = _zone(1);
  final cloud = _zone(1, DnsProvider.cloudflare);

  for (final operation in ['update', 'remove', 'remove last']) {
    test('Route 53 $operation changes only the selected value', () async {
      final last = operation == 'remove last';
      final page = _page(_set(name, last ? [1] : [1, 2]));
      await _run((req) => req.method == 'GET' ? page : _updated,
          (bloc, requests) async {
        final row = (await bloc.load(zone)).records.first;
        final refreshed = bloc.stream
            .firstWhere((s) => s is RecordLoaded || s is RecordFailure);
        final update = operation == 'update';
        await bloc.dispatch(update
            ? RecordUpdate(
                zone: zone,
                record: row.copyWith(content: '192.0.2.3', ttl: 600))
            : RecordRemove(zone: zone, record: row));
        expect(await refreshed.timeout(const Duration(seconds: 5)),
            isA<RecordLoaded>());
        final body = requests.singleWhere((r) => r.method == 'POST').body;
        final changes = RegExp('<Change>(.*?)</Change>', dotAll: true)
            .allMatches(body)
            .map((m) => m[1]!)
            .toList();
        expect(changes, hasLength(last ? 1 : 2));
        expect(changes.first, contains('<Action>DELETE</Action>'));
        expect(changes.first, contains(_set(name, last ? [1] : [1, 2])));
        if (!last) {
          expect(changes.last, contains('<Action>CREATE</Action>'));
          expect(changes.last, contains('<TTL>${update ? 600 : 300}</TTL>'));
          expect(changes.last, isNot(contains('<Value>192.0.2.1</Value>')));
          expect(changes.last, contains('<Value>192.0.2.2</Value>'));
          if (update) {
            expect(changes.last, contains('<Value>192.0.2.3</Value>'));
          }
        }
      });
    });
  }

  const cursor = '<NextRecordName>next.example1.invalid.</NextRecordName>'
      '<NextRecordType>A</NextRecordType><NextRecordIdentifier>east</NextRecordIdentifier>';
  test('Route 53 follows all cursor fields, deduplicates and protects policies',
      () async {
    final first = _set(name, [1, 2]);
    final weighted = _set('next.example1.invalid.', [3],
        policy: '<SetIdentifier>east</SetIdentifier><Weight>3</Weight>');
    await _run(
        (req) => req.uri.queryParameters.containsKey('name')
            ? _page(first + weighted)
            : _page(first, cursor: cursor), (bloc, requests) async {
      final rows = (await bloc.load(zone)).records;
      expect(requests, hasLength(2));
      expect(requests.last.uri.queryParameters,
          containsPair('name', 'next.example1.invalid.'));
      expect(requests.last.uri.queryParameters, containsPair('type', 'A'));
      expect(requests.last.uri.queryParameters,
          containsPair('identifier', 'east'));
      expect(
          rows.map((r) => r.content), ['192.0.2.1', '192.0.2.2', '192.0.2.3']);
      expect(rows.last.editable, isFalse);
      await bloc.dispatch(RecordRemove(zone: zone, record: rows.last));
      expect(requests.where((r) => r.method != 'GET'), isEmpty);
    });
  });

  test('an alias is displayed without a destructive value editor', () async {
    const alias =
        '<ResourceRecordSet><Name>alias.example1.invalid.</Name><Type>A</Type>'
        '<AliasTarget><HostedZoneId>Z1</HostedZoneId><DNSName>target.example.invalid.</DNSName>'
        '<EvaluateTargetHealth>false</EvaluateTargetHealth></AliasTarget></ResourceRecordSet>';
    await _run((_) => _page(alias + _set(name, [1])), (bloc, requests) async {
      final rows = (await bloc.load(zone)).records;
      expect(rows.first.content, 'target.example.invalid.');
      expect(rows.first.editable, isFalse);
      expect(rows.last.editable, isTrue);
    });
  });

  test('a completed write cannot refresh the previous zone over a new zone',
      () async {
    final writing = Completer<void>();
    final release = Completer<Object>();
    final next = _zone(2);
    await _run((r) {
      if (r.method == 'POST') {
        writing.complete();
        return release.future;
      }
      return _page(_set(name, [1, 2]));
    }, (bloc, requests) async {
      final rows = (await bloc.load(zone)).records;
      final write = bloc.dispatch(RecordRemove(zone: zone, record: rows.first));
      await writing.future.timeout(const Duration(seconds: 5));
      final current = await bloc.load(next);
      release.complete(_updated);
      await write;
      expect(bloc.state, same(current));
      expect(requests.map((r) => r.method), ['GET', 'POST', 'GET']);
    });
  });

  test('a repeated Route 53 cursor cannot loop or publish a partial list',
      () async {
    await _run((_) => _page(_set(name, [1]), cursor: cursor),
        (bloc, requests) async {
      await bloc.dispatch(RecordSync(zone));
      expect(bloc.state, isA<RecordFailure>());
      expect(requests, hasLength(2));
    });
  });

  test('Cloudflare paginates and deduplicates by record ID', () async {
    await _run(
        (r) => r.uri.queryParameters['page'] == '1'
            ? _cfPage(1, [1, 2])
            : _cfPage(2, [2, 3]), (bloc, requests) async {
      final rows = (await bloc.load(cloud)).records;
      expect(requests.map((r) => r.uri.queryParameters['page']), ['1', '2']);
      expect(rows.map((r) => r.id), ['record1', 'record2', 'record3']);
    });
  });

  test('Cloudflare edits can rename a row but retain its original record ID',
      () async {
    await _run((r) {
      if (r.method == 'GET') return _cfPage(1, [1], pages: 1);
      return {
        'success': true,
        'errors': [],
        'messages': [],
        'result': _cfRecord(1)
      };
    }, (bloc, requests) async {
      final row = (await bloc.load(cloud)).records.single;
      await bloc.dispatch(RecordUpdate(
          zone: cloud, record: row.copyWith(name: 'new.example.invalid')));
      expect(bloc.state, isA<RecordLoaded>());
      final write = requests.singleWhere((r) => r.method != 'GET');
      expect(write.uri.path, endsWith('/Z1/dns_records/record1'));
      expect(jsonDecode(write.body)['name'], 'new.example.invalid');
    });
  });

  test('an empty Cloudflare zone may report zero pages', () async {
    await _run((_) => _cfPage(1, [], pages: 0, total: 0),
        (bloc, requests) async {
      expect((await bloc.load(cloud)).records, isEmpty);
      expect(requests, hasLength(1));
    });
  });

  for (final provider in [zone, cloud]) {
    test('${provider.provider} page two failure does not publish page one',
        () async {
      await _run((r) {
        if (provider == cloud) {
          return r.uri.queryParameters['page'] == '1' ? _cfPage(1, [1]) : 503;
        }
        return r.uri.queryParameters.containsKey('name')
            ? 503
            : _page(_set(name, [1]), cursor: cursor);
      }, (bloc, requests) async {
        await bloc.dispatch(RecordSync(provider));
        expect(bloc.state, isA<RecordFailure>());
        expect(requests, hasLength(2));
      });
    });
  }

  for (final sameZone in [false, true]) {
    test('late reads cannot replace a newer result, same zone=$sameZone',
        () async {
      final entered = Completer<void>();
      final previous = Completer<Object>();
      await _run((r) {
        if (!entered.isCompleted) {
          entered.complete();
          return previous.future;
        }
        return _page(_set(name, [2]));
      }, (bloc, requests) async {
        final stale = bloc.dispatch(RecordSync(sameZone ? zone : _zone(2)));
        await entered.future.timeout(const Duration(seconds: 5));
        final latest = await bloc.load(zone);
        previous.complete(_page(_set(name, [1])));
        await stale;
        expect(bloc.state, same(latest));
        expect(latest.records.single.content, '192.0.2.2');
      });
    });
  }

  test('zone switches clear prior rows and stale edits cannot write', () async {
    final next = _zone(2);
    await _run((_) => _page(_set(name, [1])), (bloc, requests) async {
      final old = (await bloc.load(zone)).records.single;
      final loading = bloc.stream.firstWhere((s) => s is RecordLoading);
      await bloc.load(next);
      expect((await loading as RecordLoading).records, isNull);
      await bloc.dispatch(RecordUpdate(zone: zone, record: old));
      expect(bloc.state.zone, next);
      await bloc.dispatch(RecordRemove(zone: next, record: old));
      expect(requests.where((r) => r.method != 'GET'), isEmpty);
    });
  });
}
