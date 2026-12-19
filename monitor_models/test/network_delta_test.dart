import 'package:monitor_models/monitor_models.dart';
import 'package:test/test.dart';

ActivityNetwork network(List<String> names) => ActivityNetwork.fromJson({
  'available': true,
  'interfaces': [
    for (final name in names) {'name': name, 'received_bytes': 42},
  ],
});

void main() {
  test('full interface lists add and remove network devices', () {
    final before = network(['en0', 'old']);
    final after = network(['en0', 'utun0']);
    final merged = before.applyDelta(after.toDeltaJson());
    expect(merged.interfaces.map((interface) => interface.name), [
      'en0',
      'utun0',
    ]);
    expect(merged.toJson(), after.toJson());
    expect(before.interfaces.map((interface) => interface.name), [
      'en0',
      'old',
    ]);
  });

  test('an explicit empty interface list clears the previous devices', () {
    final merged = network(['en0']).applyDelta(network([]).toDeltaJson());
    expect(merged.interfaces, isEmpty);
  });

  test('a missing interface field preserves the previous devices', () {
    final before = network(['en0']);
    final merged = before.applyDelta({'available': true});
    expect(merged.interfaces.map((interface) => interface.name), ['en0']);
    expect(
      merged.interfaces.single.toJson(),
      before.interfaces.single.toJson(),
    );
  });
}
