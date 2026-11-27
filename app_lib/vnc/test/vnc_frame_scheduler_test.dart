import 'package:app_vnc/app_vnc.dart';
import 'package:test/test.dart';

void main() {
  group('VncFrameScheduler', () {
    test(
      'applies uniform 60 FPS (16667us) and 30 FPS (33333us) budgets independent of resolution',
      () {
        expect(VncFrameRateTarget.fps60.frameIntervalUs, 16667);
        expect(VncFrameRateTarget.fps30.frameIntervalUs, 33333);

        final s60 = VncFrameScheduler(
          sessionGeneration: 1,
          minFrameIntervalUs: VncFrameRateTarget.fps60.frameIntervalUs,
        );
        expect(
          s60.setConsumerState(consumerId: 1, active: true, nowUs: 0).action,
          VncScheduleAction.none,
        );

        // First commit publishes immediately at t=0; next deadline is 16667us
        // (not truncated to 16000us, and no 50ms/100ms resolution cap).
        s60.onUpdateBegin();
        final first = s60.onUpdateCommitted(pixelsUpdated: true, nowUs: 0);
        expect(first.action, VncScheduleAction.publishNow);
        expect(s60.nextPublishDeadlineUs, 16667);

        // Fast ACK at t=4000us + new commit schedules a single timer for exact
        // remaining 12667us (never waiting another full 16667us).
        expect(
          s60.onFrameAcknowledged(first.token!, nowUs: 4000).action,
          VncScheduleAction.none,
        );
        s60.onUpdateBegin();
        final secondWait = s60.onUpdateCommitted(
          pixelsUpdated: true,
          nowUs: 4000,
        );
        expect(secondWait.action, VncScheduleAction.scheduleTimer);
        expect(secondWait.timerDelayUs, 12667);

        // Another commit before deadline does not create a second timer.
        s60.onUpdateBegin();
        final duplicateTimer = s60.onUpdateCommitted(
          pixelsUpdated: true,
          nowUs: 10000,
        );
        expect(duplicateTimer.action, VncScheduleAction.none);
        expect(s60.coalescedDemands, 1);

        // Timer fires at deadline 16667us -> publishes immediately.
        final secondPub = s60.onTimerFired(16667);
        expect(secondPub.action, VncScheduleAction.publishNow);
        expect(secondPub.committedVersion, 3);
        expect(s60.nextPublishDeadlineUs, 33334);

        // 30 FPS configuration uses 33333us interval.
        final s30 = VncFrameScheduler(
          sessionGeneration: 1,
          minFrameIntervalUs: VncFrameRateTarget.fps30.frameIntervalUs,
        );
        s30.setConsumerState(consumerId: 1, active: true, nowUs: 0);
        s30.onUpdateBegin();
        final f30 = s30.onUpdateCommitted(pixelsUpdated: true, nowUs: 1000);
        expect(f30.action, VncScheduleAction.publishNow);
        expect(s30.nextPublishDeadlineUs, 34333);
      },
    );

    test(
      'publishes immediately when ACK returns past deadline without catch-up burst or idle duplicates',
      () {
        final scheduler = VncFrameScheduler(
          sessionGeneration: 1,
          minFrameIntervalUs: 16667,
        );
        scheduler.setConsumerState(consumerId: 1, active: true, nowUs: 0);

        scheduler.onUpdateBegin();
        final first = scheduler.onUpdateCommitted(
          pixelsUpdated: true,
          nowUs: 0,
        );
        expect(first.action, VncScheduleAction.publishNow);

        // Multiple updates arrive while consumer is busy -> zero snapshots.
        for (var i = 0; i < 5; i++) {
          scheduler.onUpdateBegin();
          final d = scheduler.onUpdateCommitted(
            pixelsUpdated: true,
            nowUs: 5000 + i * 2000,
          );
          expect(d.action, VncScheduleAction.none);
        }
        expect(scheduler.snapshotsPublished, 1);
        expect(scheduler.committedVersion, 6);
        expect(scheduler.coalescedDemands, 4);

        // ACK arrives late at t=50000us (well past deadline 16667us):
        // publishes immediately (does not wait another 16667us) and sets next
        // deadline relative to now (50000 + 16667), preventing catch-up loops.
        final second = scheduler.onFrameAcknowledged(
          first.token!,
          nowUs: 50000,
        );
        expect(second.action, VncScheduleAction.publishNow);
        expect(second.committedVersion, 6);
        expect(scheduler.nextPublishDeadlineUs, 66667);

        // ACK returns at t=200000us with NO new dirty commits -> does not
        // publish duplicate frame to pad FPS.
        final idleAck = scheduler.onFrameAcknowledged(
          second.token!,
          nowUs: 200000,
        );
        expect(idleAck.action, VncScheduleAction.none);
        expect(scheduler.snapshotsPublished, 2);
      },
    );

    test(
      'uncapped minFrameIntervalUs=0 remains strictly gated by single in-flight credit',
      () {
        final scheduler = VncFrameScheduler(
          sessionGeneration: 1,
          minFrameIntervalUs: 0,
        );
        scheduler.setConsumerState(consumerId: 1, active: true, nowUs: 0);

        scheduler.onUpdateBegin();
        final first = scheduler.onUpdateCommitted(
          pixelsUpdated: true,
          nowUs: 100,
        );
        expect(first.action, VncScheduleAction.publishNow);

        // Without ACK, subsequent commits must not publish.
        scheduler.onUpdateBegin();
        expect(
          scheduler.onUpdateCommitted(pixelsUpdated: true, nowUs: 101).action,
          VncScheduleAction.none,
        );
        expect(scheduler.maxOutstanding, 1);
        expect(scheduler.snapshotsPublished, 1);

        // Once ACK arrives, immediately publishes latest without any timer.
        final second = scheduler.onFrameAcknowledged(first.token!, nowUs: 102);
        expect(second.action, VncScheduleAction.publishNow);
        expect(second.committedVersion, 2);
        expect(scheduler.hasScheduledTimer, isFalse);
      },
    );

    test(
      'respects stable commit boundary when ACK or timer fires mid-update and blocks publish on abort',
      () {
        final scheduler = VncFrameScheduler(
          sessionGeneration: 1,
          minFrameIntervalUs: 16667,
        );
        scheduler.setConsumerState(consumerId: 1, active: true, nowUs: 0);

        scheduler.onUpdateBegin();
        final first = scheduler.onUpdateCommitted(
          pixelsUpdated: true,
          nowUs: 0,
        );
        expect(first.action, VncScheduleAction.publishNow);

        // Begin a second multi-rectangle update; ACK and timer arrive mid-decode.
        scheduler.onUpdateBegin();
        final ackDuringDecode = scheduler.onFrameAcknowledged(
          first.token!,
          nowUs: 20000,
        );
        expect(ackDuringDecode.action, VncScheduleAction.none);
        expect(scheduler.outstandingToken, isNull);

        final timerDuringDecode = scheduler.onTimerFired(21000);
        expect(timerDuringDecode.action, VncScheduleAction.none);

        // Committing the update releases the gate and publishes immediately.
        final committed = scheduler.onUpdateCommitted(
          pixelsUpdated: true,
          nowUs: 22000,
        );
        expect(committed.action, VncScheduleAction.publishNow);
        expect(committed.committedVersion, 2);

        // Begin a third update that fails mid-decode -> abort permanently stops
        // publishing so partial framebuffer contents are never exported.
        scheduler.onFrameAcknowledged(committed.token!, nowUs: 40000);
        scheduler.onUpdateBegin();
        scheduler.onUpdateAborted();
        expect(scheduler.isStopped, isTrue);
        expect(
          scheduler.onUpdateCommitted(pixelsUpdated: true, nowUs: 60000).action,
          VncScheduleAction.none,
        );
      },
    );

    test(
      'ignores duplicate, unknown, wrong-session, and wrong-consumer ACKs idempotently',
      () {
        final scheduler = VncFrameScheduler(
          sessionGeneration: 2,
          minFrameIntervalUs: 0,
        );
        scheduler.setConsumerState(consumerId: 1, active: true, nowUs: 0);
        scheduler.onUpdateBegin();
        final first = scheduler.onUpdateCommitted(
          pixelsUpdated: true,
          nowUs: 0,
        );
        final token = first.token!;

        // Queue another update so any spurious credit release would publish.
        scheduler.onUpdateBegin();
        scheduler.onUpdateCommitted(pixelsUpdated: true, nowUs: 10);

        // Wrong session generation
        expect(
          scheduler
              .onFrameAcknowledged(
                VncFrameToken(
                  sessionGeneration: 1,
                  surfaceEpoch: token.surfaceEpoch,
                  frameId: token.frameId,
                  consumerId: token.consumerId,
                ),
                nowUs: 20,
              )
              .action,
          VncScheduleAction.none,
        );
        // Wrong frameId
        expect(
          scheduler
              .onFrameAcknowledged(
                VncFrameToken(
                  sessionGeneration: token.sessionGeneration,
                  surfaceEpoch: token.surfaceEpoch,
                  frameId: token.frameId + 99,
                  consumerId: token.consumerId,
                ),
                nowUs: 20,
              )
              .action,
          VncScheduleAction.none,
        );
        // Wrong consumerId
        expect(
          scheduler
              .onFrameAcknowledged(
                VncFrameToken(
                  sessionGeneration: token.sessionGeneration,
                  surfaceEpoch: token.surfaceEpoch,
                  frameId: token.frameId,
                  consumerId: token.consumerId + 1,
                ),
                nowUs: 20,
              )
              .action,
          VncScheduleAction.none,
        );
        expect(scheduler.ignoredAcks, 3);
        expect(scheduler.outstandingToken, token);

        // Matching ACK publishes next frame.
        final second = scheduler.onFrameAcknowledged(token, nowUs: 30);
        expect(second.action, VncScheduleAction.publishNow);

        // Duplicate ACK of first token is ignored and cannot free second token.
        expect(
          scheduler.onFrameAcknowledged(token, nowUs: 40).action,
          VncScheduleAction.none,
        );
        expect(scheduler.outstandingToken, second.token);
        expect(scheduler.ignoredAcks, 4);
      },
    );

    test(
      'retires old-epoch outstanding token on resize without fabricating credit and publishes new epoch after pixels commit',
      () {
        final scheduler = VncFrameScheduler(
          sessionGeneration: 1,
          minFrameIntervalUs: 16667,
        );
        scheduler.setConsumerState(consumerId: 1, active: true, nowUs: 0);

        scheduler.onUpdateBegin();
        final epoch1Frame = scheduler.onUpdateCommitted(
          pixelsUpdated: true,
          nowUs: 0,
        );
        expect(epoch1Frame.token!.surfaceEpoch, 1);

        // Resize / same-size display switch advances surfaceEpoch to 2 while
        // epoch-1 conversion is still outstanding.
        scheduler.onUpdateBegin();
        expect(scheduler.onSurfaceReset(), 2);
        expect(
          scheduler.onUpdateCommitted(pixelsUpdated: false, nowUs: 1000).action,
          VncScheduleAction.none,
        );
        expect(scheduler.outstandingToken, epoch1Frame.token);

        // New epoch pixels commit while epoch-1 token is still in flight ->
        // must wait for physical retirement of epoch-1 token.
        scheduler.onUpdateBegin();
        expect(
          scheduler.onUpdateCommitted(pixelsUpdated: true, nowUs: 2000).action,
          VncScheduleAction.none,
        );
        expect(scheduler.snapshotsPublished, 1);

        // Exact ACK for old epoch-1 token retires slot and immediately
        // publishes epoch-2 frame (deadline was reset on surface switch).
        final epoch2Frame = scheduler.onFrameAcknowledged(
          epoch1Frame.token!,
          nowUs: 3000,
        );
        expect(epoch2Frame.action, VncScheduleAction.publishNow);
        expect(epoch2Frame.token!.surfaceEpoch, 2);
        expect(epoch2Frame.committedVersion, 1);
      },
    );

    test(
      'static desktop detach/reattach and new consumer immediately receive committed framebuffer while stale deactivate is ignored',
      () {
        final scheduler = VncFrameScheduler(
          sessionGeneration: 1,
          minFrameIntervalUs: 16667,
        );

        // Updates arrive before any consumer attaches -> zero snapshots.
        scheduler.onUpdateBegin();
        expect(
          scheduler.onUpdateCommitted(pixelsUpdated: true, nowUs: 0).action,
          VncScheduleAction.none,
        );
        expect(scheduler.snapshotsPublished, 0);

        // Consumer 1 attaches on static desktop -> receives committed frame.
        final c1Frame = scheduler.setConsumerState(
          consumerId: 1,
          active: true,
          requestInitialFrame: true,
          nowUs: 1000,
        );
        expect(c1Frame.action, VncScheduleAction.publishNow);
        expect(c1Frame.token!.consumerId, 1);
        scheduler.onFrameAcknowledged(c1Frame.token!, nowUs: 2000);

        // Consumer 1 detaches while desktop remains completely static.
        expect(
          scheduler
              .setConsumerState(consumerId: 1, active: false, nowUs: 3000)
              .action,
          VncScheduleAction.none,
        );

        // Consumer 2 attaches on static desktop -> must NOT be blocked by
        // previous version already having been delivered to consumer 1.
        final c2Frame = scheduler.setConsumerState(
          consumerId: 2,
          active: true,
          requestInitialFrame: true,
          nowUs: 4000,
        );
        expect(c2Frame.action, VncScheduleAction.publishNow);
        expect(c2Frame.token!.consumerId, 2);

        // Late deactivate from old consumer 1 must NOT deactivate consumer 2!
        expect(
          scheduler
              .setConsumerState(consumerId: 1, active: false, nowUs: 5000)
              .action,
          VncScheduleAction.none,
        );
        expect(scheduler.isConsumerActive, isTrue);
        expect(scheduler.activeConsumerId, 2);
      },
    );
  });
}
