import 'dart:async';

/// Progress of an inference request on the shared native model.
typedef LocalInferenceActivity = ({String runId, int queuePosition});

/// FIFO arbitration shared by generation, model management and background work.
class LocalModelAccess {
  LocalModelAccess();

  static final _resources = Expando<LocalModelAccess>();
  factory LocalModelAccess.forResource(Object repository) =>
      _resources[repository] ??= LocalModelAccess();

  final _activities = StreamController<LocalInferenceActivity>.broadcast();
  Stream<LocalInferenceActivity> get activities => _activities.stream;
  final _waiting = <_Request>[];
  bool _busy = false;
  Future<void> Function()? _recover;

  Future<LocalModelLease> acquire() => request().lease;

  LocalModelRequest request({String? runId}) {
    final item = _Request(runId);
    _waiting.add(item);
    _advance();
    return LocalModelRequest._(item.result.future, () {
      if (_waiting.remove(item)) {
        item.result.completeError(StateError('Local model request cancelled'));
        _notifyWaiting();
      }
    });
  }

  void _notifyWaiting() {
    for (var i = 0; i < _waiting.length; i++) {
      final id = _waiting[i].runId;
      if (id != null) _activities.add((runId: id, queuePosition: i + 1));
    }
  }

  void _advance() {
    if (!_busy && _waiting.isNotEmpty) {
      _busy = true;
      final item = _waiting.removeAt(0);
      final recovery = _recover;
      final lease = LocalModelLease._(
        () {
          _busy = false;
          _advance();
        },
        (reset) => _recover = reset,
        () {
          final id = item.runId;
          if (id != null) _activities.add((runId: id, queuePosition: 0));
        },
      );
      if (recovery == null) {
        item.result.complete(lease);
      } else {
        Future.sync(recovery).then(
          (_) {
            _recover = null;
            item.result.complete(lease);
          },
          onError: (Object error, StackTrace stack) {
            item.result.completeError(error, stack);
            lease.release();
          },
        );
      }
    }
    _notifyWaiting();
  }

  Future<T> run<T>(Future<T> Function() operation) async {
    final lease = await acquire();
    try {
      return await operation();
    } finally {
      lease.release();
    }
  }
}

class _Request {
  _Request(this.runId);
  final String? runId;
  final result = Completer<LocalModelLease>();
}

class LocalModelRequest {
  LocalModelRequest._(this.lease, this.cancelWaiting);
  final Future<LocalModelLease> lease;
  final void Function() cancelWaiting;
}

class LocalModelLease {
  LocalModelLease._(this._release, this._quarantine, this.generationStarted);
  final void Function() _release;
  final void Function(Future<void> Function()) _quarantine;
  final void Function() generationStarted;
  bool _released = false;

  /// Every subsequent owner must first obtain a confirmed backend reset.
  void requireRecovery(Future<void> Function() reset) {
    if (!_released) _quarantine(reset);
  }

  void release() {
    if (_released) return;
    _released = true;
    _release();
  }
}
