part of 'agent_loop.dart';

/// Results arrive independently. A batch may yield once, only when every
/// outstanding read has entered its backend and at least one result is usable.
/// The provisional projection is never appended to the canonical transcript.
class _ToolBatch {
  _ToolBatch(this.model, this.calls, this.grace)
    : _results = List.filled(calls.length, null);

  final ModelMessage model;
  final List<FunctionCall> calls;
  final Duration? grace;
  final List<FunctionExecutionResult?> _results;
  final _started = <int>{};
  final _ready = Completer<void>();
  final _settled = Completer<void>();
  Timer? _timer;
  int _finished = 0;
  bool _hasResult = false;
  (Object, StackTrace)? _failure;

  bool get complete => _settled.isCompleted;

  // Proposals made before a batch has finished must not repeat work, reuse
  // call IDs or introduce tools absent from the read-only request.
  bool accepts(List<FunctionCall> proposed, List<Tool> available) {
    if (proposed.isEmpty) return false;
    final allowed = {
      for (final t in available)
        if (t.independentRead) t.name,
    };
    final ids = <String>{};
    final requests = <(String, String)>{};
    try {
      for (final call in [...calls, ...proposed]) {
        final args = jsonDecode(
          call.arguments.trim().isEmpty ? '{}' : call.arguments,
          reviver: (_, value) => value is Map<String, dynamic>
              ? {for (final key in value.keys.toList()..sort()) key: value[key]}
              : value,
        );
        if (args is! Map ||
            call.id.isEmpty ||
            !ids.add(call.id) ||
            !requests.add((call.name, jsonEncode(args)))) {
          return false;
        }
      }
    } on FormatException {
      return false;
    }
    return proposed.every((call) => allowed.contains(call.name));
  }

  void started(int index) {
    if (grace == null || _ready.isCompleted || _failure != null) return;
    _started.add(index);
    if (_timer == null && _started.length == calls.length && _hasResult) {
      _timer = Timer(grace!, _wake);
    }
  }

  void _wake() {
    _timer?.cancel();
    if (!_ready.isCompleted) _ready.complete();
  }

  void submit(int index, Future<FunctionExecutionResult> task) {
    task
        .then<void>(
          (result) {
            _results[index] = result;
            _hasResult |= !result.isError;
            started(index);
          },
          onError: (Object error, StackTrace stack) {
            _failure ??= (error, stack);
            // A failure must not leave another mutation running after teardown.
            _timer?.cancel();
          },
        )
        .whenComplete(() {
          if (++_finished == calls.length) {
            _settled.complete();
            _wake();
          }
        });
  }

  Future<void> wait(Future<void>? cancelled, {bool join = false}) async {
    if (cancelled == null) {
      await _settled.future;
    } else {
      await Future.any([join ? _settled.future : _ready.future, cancelled]);
    }
    final failure = _failure;
    if (failure != null) {
      Error.throwWithStackTrace(failure.$1, failure.$2);
    }
  }

  void close() => _wake();

  FunctionExecutionResultMessage get projection =>
      FunctionExecutionResultMessage(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        results: [
          for (final (i, call) in calls.indexed)
            _results[i] ??
                FunctionExecutionResult(
                  id: call.id,
                  name: call.name,
                  arguments: call.arguments,
                  content: const [
                    TextPart('{"status":"pending","result":null}'),
                  ],
                ),
        ],
      );
}
