import 'package:dio/dio.dart';
import 'package:route53/route53.dart';
import 'package:test/test.dart';

Future<ListResourceRecordSetsResponse> _parse(
  String records, {
  String? next,
  bool declaration = true,
}) async {
  final prefix = declaration ? '<?xml version="1.0" encoding="UTF-8"?>' : '';
  final body = ResponseBody.fromString(
    '$prefix<ListResourceRecordSetsResponse>'
    '<ResourceRecordSets>$records</ResourceRecordSets>'
    '<IsTruncated>${next != null}</IsTruncated>${next ?? ''}'
    '<MaxItems>300</MaxItems></ListResourceRecordSetsResponse>',
    200,
    headers: {
      Headers.contentTypeHeader: ['application/xml']
    },
  );
  final data = await XmlTransformer().transformResponse(
    RequestOptions(path: '/hostedzone/fixture/rrset'),
    body,
  );
  return ListResourceRecordSetsResponse.fromJson(data as Map<String, Object?>);
}

void main() {
  test('numeric-looking routing IDs and continuation keys stay exact strings',
      () async {
    final page = await _parse(
      '<ResourceRecordSet><Name>www.example.invalid.</Name><Type>A</Type>'
      '<SetIdentifier>001</SetIdentifier><Weight>5</Weight><TTL>300</TTL>'
      '<ResourceRecords><ResourceRecord><Value>192.0.2.1</Value></ResourceRecord></ResourceRecords>'
      '</ResourceRecordSet>',
      next: '<NextRecordName>www.example.invalid.</NextRecordName>'
          '<NextRecordType>A</NextRecordType><NextRecordIdentifier>002</NextRecordIdentifier>',
    );
    expect(page.resourceRecordSets.single.setIdentifier, '001');
    expect(page.resourceRecordSets.single.weight, 5);
    expect(page.nextRecordIdentifier, '002');
  });

  test('an alias in a listing deserializes with the AWS DNSName field',
      () async {
    final page = await _parse(
      '<ResourceRecordSet><Name>www.example.invalid.</Name><Type>A</Type>'
      '<AliasTarget><HostedZoneId>Z1</HostedZoneId>'
      '<DNSName>target.example.invalid.</DNSName>'
      '<EvaluateTargetHealth>false</EvaluateTargetHealth></AliasTarget></ResourceRecordSet>',
    );
    final target = page.resourceRecordSets.single.aliasTarget!;
    expect(target.dnsName, 'target.example.invalid.');
    expect(target.evaluateTargetHealth, isFalse);
  });

  test('an empty final page is an empty collection', () async {
    expect((await _parse('')).resourceRecordSets, isEmpty);
  });

  test('XML content without a declaration is still decoded', () async {
    final page = await _parse(
      '<ResourceRecordSet><Name>www.example.invalid.</Name><Type>TXT</Type>'
      '<TTL>60</TTL><ResourceRecords><ResourceRecord><Value>001</Value></ResourceRecord>'
      '</ResourceRecords></ResourceRecordSet>',
      declaration: false,
    );
    expect(page.resourceRecordSets.single.resourceRecords!.single.value, '001');
  });
}
