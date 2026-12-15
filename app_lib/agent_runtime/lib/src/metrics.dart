import 'dart:async';

/// Per-run, monotonic measurements. Stages can nest or overlap. No prompts,
/// tool names, arguments or outputs are kept in this aggregation.
class AgentMetrics {
  final _stages = <String, ({int count, int total, int max})>{};
  final _counters = <String, int>{};

  void add(String key, [int value = 1]) =>
      _counters[key] = (_counters[key] ?? 0) + value;

  void record(String stage, Stopwatch watch) {
    final us = watch.elapsedMicroseconds;
    final prev = _stages[stage] ?? (count: 0, total: 0, max: 0);
    _stages[stage] = (
      count: prev.count + 1,
      total: prev.total + us,
      max: prev.max > us ? prev.max : us,
    );
  }

  Future<T> measure<T>(String stage, FutureOr<T> Function() action) async {
    final watch = Stopwatch()..start();
    try {
      return await action();
    } finally {
      record(stage, watch);
    }
  }

  Map<String, Object?> toJson() => {
    'stages': {
      for (final e in _stages.entries)
        e.key: {
          'count': e.value.count,
          'total_us': e.value.total,
          'max_us': e.value.max,
        },
    },
    'counters': {..._counters},
  };
}
