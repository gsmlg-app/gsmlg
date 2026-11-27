import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../models/vnc_models.dart';

/// Action returned by [VncFrameScheduler] transitions for the worker loop to
/// perform as a thin side-effect layer.
enum VncScheduleAction { none, publishNow, scheduleTimer, cancelTimer }

/// Pure scheduling output describing what side effect the worker should execute
/// after a state transition.
@immutable
class VncScheduleDecision {
  const VncScheduleDecision._({
    required this.action,
    this.token,
    this.committedVersion,
    this.timerDelayUs,
    this.cancelExistingTimer = false,
  });

  const VncScheduleDecision.none({bool cancelExistingTimer = false})
    : this._(
        action: cancelExistingTimer
            ? VncScheduleAction.cancelTimer
            : VncScheduleAction.none,
        cancelExistingTimer: cancelExistingTimer,
      );

  const VncScheduleDecision.publishNow({
    required VncFrameToken token,
    required int committedVersion,
    bool cancelExistingTimer = false,
  }) : this._(
         action: VncScheduleAction.publishNow,
         token: token,
         committedVersion: committedVersion,
         cancelExistingTimer: cancelExistingTimer,
       );

  const VncScheduleDecision.scheduleTimer({
    required int timerDelayUs,
    bool cancelExistingTimer = false,
  }) : this._(
         action: VncScheduleAction.scheduleTimer,
         timerDelayUs: timerDelayUs,
         cancelExistingTimer: cancelExistingTimer,
       );

  final VncScheduleAction action;
  final VncFrameToken? token;
  final int? committedVersion;
  final int? timerDelayUs;
  final bool cancelExistingTimer;
}

/// Pure, clock-injected presentation scheduler and single-token credit gate for
/// VNC worker-to-UI framebuffer snapshots.
///
/// Key invariants:
/// - Presentation pacing uses microsecond monotonic timestamps and is
///   completely decoupled from framebuffer resolution.
/// - At most one full-frame snapshot token is outstanding at any time.
/// - Snapshots are only emitted at stable protocol commit boundaries
///   (`!applyingUpdate`) and never while decoding is in progress or aborted.
/// - Duplicate, stale-session, or unknown ACKs are ignored idempotently and
///   never fabricate extra credit.
/// - A retiring token from an earlier `surfaceEpoch` or consumer can still
///   release the single in-flight slot if and only if it matches the exact
///   recorded [outstandingToken].
class VncFrameScheduler {
  VncFrameScheduler({
    required this.sessionGeneration,
    required int minFrameIntervalUs,
    int initialSurfaceEpoch = 1,
  }) : minFrameIntervalUs = minFrameIntervalUs < 0 ? 0 : minFrameIntervalUs,
       _surfaceEpoch = initialSurfaceEpoch;

  final int sessionGeneration;
  final int minFrameIntervalUs;

  int _surfaceEpoch;
  int _committedVersion = 0;
  int _nextFrameId = 0;

  bool _stopped = false;
  bool _applyingUpdate = false;
  bool _consumerActive = false;
  int? _activeConsumerId;

  int _publishedEpoch = -1;
  int _publishedVersion = 0;
  int _publishedConsumerId = -1;

  VncFrameToken? _outstandingToken;
  int? _nextPublishDeadlineUs;
  bool _timerScheduled = false;
  int? _timerTargetUs;

  // Cumulative diagnostic counters.
  int _totalCommittedVersions = 0;
  int _snapshotsPublished = 0;
  int _coalescedDemands = 0;
  int _acknowledgedFrames = 0;
  int _ignoredAcks = 0;
  int _maxOutstanding = 0;

  int get surfaceEpoch => _surfaceEpoch;
  int get committedVersion => _committedVersion;
  bool get isStopped => _stopped;
  bool get isApplyingUpdate => _applyingUpdate;
  bool get isConsumerActive => _consumerActive;
  int? get activeConsumerId => _activeConsumerId;
  VncFrameToken? get outstandingToken => _outstandingToken;
  int? get nextPublishDeadlineUs => _nextPublishDeadlineUs;
  bool get hasScheduledTimer => _timerScheduled;

  int get totalCommittedVersions => _totalCommittedVersions;
  int get snapshotsPublished => _snapshotsPublished;
  int get coalescedDemands => _coalescedDemands;
  int get acknowledgedFrames => _acknowledgedFrames;
  int get ignoredAcks => _ignoredAcks;
  int get maxOutstanding => _maxOutstanding;
  int get currentOutstanding => _outstandingToken == null ? 0 : 1;

  /// Whether the current surface has a valid committed pixel version that has
  /// not yet been published to the active consumer.
  bool get hasUnpublishedFrame =>
      _committedVersion > 0 &&
      _activeConsumerId != null &&
      (_surfaceEpoch != _publishedEpoch ||
          _committedVersion != _publishedVersion ||
          _activeConsumerId != _publishedConsumerId);

  /// Marks the start of applying a `FramebufferUpdate` before any `await` in
  /// rectangle decoding. While applying, snapshots are never exported.
  void onUpdateBegin() {
    if (_stopped) {
      return;
    }
    _applyingUpdate = true;
  }

  /// Advances the surface epoch on desktop resize or display layout switch.
  ///
  /// Does not clear [_outstandingToken]: any physically running conversion for
  /// the prior surface still occupies the single in-flight slot until its exact
  /// token is acknowledged.
  int onSurfaceReset() {
    _surfaceEpoch++;
    _committedVersion = 0;
    _nextPublishDeadlineUs = null;
    return _surfaceEpoch;
  }

  /// Completes a `FramebufferUpdate` commit boundary and evaluates whether a
  /// snapshot can be published immediately or needs a pacing timer.
  VncScheduleDecision onUpdateCommitted({
    required bool pixelsUpdated,
    required int nowUs,
  }) {
    _applyingUpdate = false;
    if (_stopped) {
      return _cancelTimerDecision();
    }
    if (pixelsUpdated) {
      if (_committedVersion > 0 &&
          (_surfaceEpoch != _publishedEpoch ||
              _committedVersion != _publishedVersion)) {
        _coalescedDemands++;
      }
      _committedVersion++;
      _totalCommittedVersions++;
    }
    return _evaluate(nowUs);
  }

  /// Aborts an in-progress `FramebufferUpdate` (decode error or teardown).
  ///
  /// Permanently stops publishing so half-decoded framebuffer contents can
  /// never be exported.
  VncScheduleDecision onUpdateAborted() {
    _applyingUpdate = false;
    return stop();
  }

  /// Updates the primary rendering consumer's active state.
  ///
  /// Stale deactivate/activate signals from superseded consumer IDs are
  /// ignored so widget replacement races cannot disable a newer consumer.
  VncScheduleDecision setConsumerState({
    required int? consumerId,
    required bool active,
    bool requestInitialFrame = false,
    required int nowUs,
  }) {
    if (_stopped) {
      return _cancelTimerDecision();
    }

    if (!active) {
      if (consumerId != null &&
          _activeConsumerId != null &&
          consumerId != _activeConsumerId) {
        return const VncScheduleDecision.none();
      }
      _consumerActive = false;
      if (consumerId == null) {
        _activeConsumerId = null;
      }
      return _cancelTimerDecision();
    }

    if (consumerId == null) {
      return const VncScheduleDecision.none();
    }

    if (_activeConsumerId != null && consumerId < _activeConsumerId!) {
      return const VncScheduleDecision.none();
    }

    final isNewConsumer = consumerId != _activeConsumerId;
    if (isNewConsumer || requestInitialFrame) {
      _activeConsumerId = consumerId;
      _publishedEpoch = -1;
      _publishedVersion = 0;
      _publishedConsumerId = -1;
      _nextPublishDeadlineUs = null;
    }
    _consumerActive = true;
    return _evaluate(nowUs);
  }

  /// Retires the single outstanding token if [token] matches it exactly.
  ///
  /// Duplicate, unknown, wrong-session, or already-retired tokens are ignored
  /// idempotently without modifying credit or active state.
  VncScheduleDecision onFrameAcknowledged(
    VncFrameToken token, {
    required int nowUs,
  }) {
    final outstanding = _outstandingToken;
    if (outstanding == null || token != outstanding) {
      _ignoredAcks++;
      return const VncScheduleDecision.none();
    }
    _outstandingToken = null;
    _acknowledgedFrames++;
    if (_stopped) {
      return _cancelTimerDecision();
    }
    return _evaluate(nowUs);
  }

  /// Invoked when the single pacing timer fires at [nowUs].
  VncScheduleDecision onTimerFired(int nowUs) {
    _timerScheduled = false;
    _timerTargetUs = null;
    if (_stopped) {
      return const VncScheduleDecision.none();
    }
    return _evaluate(nowUs);
  }

  /// Stops scheduling and cancels any pending pacing timer.
  VncScheduleDecision stop() {
    _stopped = true;
    _applyingUpdate = false;
    _consumerActive = false;
    return _cancelTimerDecision();
  }

  VncScheduleDecision _cancelTimerDecision() {
    final hadTimer = _timerScheduled;
    _timerScheduled = false;
    _timerTargetUs = null;
    return VncScheduleDecision.none(cancelExistingTimer: hadTimer);
  }

  VncScheduleDecision _evaluate(int nowUs) {
    if (_stopped || !_consumerActive || !hasUnpublishedFrame) {
      return _cancelTimerDecision();
    }
    if (_applyingUpdate) {
      return const VncScheduleDecision.none();
    }
    if (_outstandingToken != null) {
      return _cancelTimerDecision();
    }

    final deadline = _nextPublishDeadlineUs;
    if (minFrameIntervalUs == 0 || deadline == null || nowUs >= deadline) {
      final hadTimer = _timerScheduled;
      _timerScheduled = false;
      _timerTargetUs = null;

      _nextFrameId++;
      final consumerId = _activeConsumerId!;
      final token = VncFrameToken(
        sessionGeneration: sessionGeneration,
        surfaceEpoch: _surfaceEpoch,
        frameId: _nextFrameId,
        consumerId: consumerId,
      );
      _outstandingToken = token;
      _publishedEpoch = _surfaceEpoch;
      _publishedVersion = _committedVersion;
      _publishedConsumerId = consumerId;
      _nextPublishDeadlineUs = minFrameIntervalUs > 0
          ? nowUs + minFrameIntervalUs
          : null;
      _snapshotsPublished++;
      _maxOutstanding = math.max(_maxOutstanding, 1);

      return VncScheduleDecision.publishNow(
        token: token,
        committedVersion: _committedVersion,
        cancelExistingTimer: hadTimer,
      );
    }

    if (_timerScheduled && _timerTargetUs == deadline) {
      return const VncScheduleDecision.none();
    }

    final hadTimer = _timerScheduled;
    _timerScheduled = true;
    _timerTargetUs = deadline;
    return VncScheduleDecision.scheduleTimer(
      timerDelayUs: deadline - nowUs,
      cancelExistingTimer: hadTimer,
    );
  }
}
