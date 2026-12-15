# Persistent Agent implementation record

The implementation starts from a clean main at e491715b2f9590cad34eeb8edcb7c78b8b555f9e on feat/persistent-agent-goals. The desktop development machine has Flutter 3.50.1 and Dart 3.14.0. The existing app uses agent_runtime, agent:<id> isolates and Drift v24. The older chat-agent-runtime.md description of dart_agent_core and schema v20 predates this checkout.

## Delivery and verification

| Stage | Implementation in this branch | Verification |
| --- | --- | --- |
| M0 | Scoped memory writes, new execution tables and incremental migration from schema 24 through 28. | Populated v24 fixture, earlier schema upgrades, fresh database, old chat and terminal records. |
| M1 | A control plane independent of Flutter owns commands, observer replay, session claims, service ports and inference admission. | Real worker isolates, on-disk restart faults and concurrent native generations with a counted backend. |
| M2 | Separate agent and project roots, revision-checked edits, bounded artifacts, process ownership and invocation approvals. | Real project files, subprocesses, detached observers, a 31-second approval and a late conflicting save from Toolbox Editor. |
| M3 | A durable goal can run several attempts, revise its plan, wait on an identified activity and respond to user commands. Parent and child have distinct sessions. | Goal, child-scope, recovery and desktop workflow tests. Only a parked goal can receive a local contract revision. |
| M4 | Provider-specific projection, compaction, bounded generation, receipt replay, artifact storage and explicit fallback consent. | Multi-call and media tests, two loopback endpoints, cancellation and installed macOS llama.cpp inference. |
| M5 | Scoped skill and plugin catalogs, pooled HTTP/stdio MCP, memory inspector, transcript search, bounded learning and version rollback. | SQLite, a loopback SSE server, a real stdio subprocess, version conflicts, revocation, source validation and deletion tests. |
| M6 | Persistent schedules, occurrence claims, signed channels, notification outbox and subject-bound HTTP/WS Gateway. | Sleep, restart, DST, stale grants, concurrent delivery and slow-client protocol tests. Mobile access is limited to the operations listed below. |
| M7 | Chat, Agents, Workspace, Editor and Automation expose the controls. Both desktop demonstrations are runnable from this checkout. | Flutter widget suites, native macOS application, iOS simulator and Android emulator. External account and other platform coverage is listed below. |

### Acceptance evidence

Test filenames below are under `app_lib/agent/test` unless a different directory is given. Protocol fixtures exchange real messages with isolated services. In the desktop workflow and scheduled demonstrations the model responses are scripted.

| Cases | Observed behavior | Reproduction |
| --- | --- | --- |
| A01 | Foreign and unknown memory scopes are rejected at the tool boundary. Reads and writes can be revoked separately. | `scoped_memory_provider_test.dart`, `agent_knowledge_test.dart` |
| A02–A05 | Identical submissions replay once, conflicting identities fail, competing writes queue, detached and headless workers complete multiple turns. | `agent_host_test.dart`, `goal_coordinator_test.dart`, `agent_gateway_test.dart` |
| A06 | A superseded worker cannot change session state, start a new generation or acquire another owner's job. A receipt for an already dispatched action must match its original epoch and target. | `agent_host_test.dart`, `child_scope_test.dart`, `invocation_recovery_test.dart`, `agent_shell_jobs_test.dart` |
| A07–A09 | On-disk restart before dispatch resumes the same invocation. An uncertain effect is parked. A committed receipt is reused. A retained provider response is retrieved with one generation POST. | `invocation_recovery_test.dart` |
| A10–A11 | A pending approval releases inference capacity for another session. A late cancellation cannot stop the next generation. Native stop acknowledgement fences handoff. | `local_agent_approval_test.dart`, `services_bridge_test.dart` |
| A12–A14 | Approval remains actionable after 31 seconds, consumes once and expires on cancellation. Changed arguments, hook, gateway and headless denials produce correlated results. | `invocation_journal_test.dart`, `invocation_recovery_test.dart`, `agent_gateway_test.dart` |
| A15–A17 | A failed file check initiates repair. The host checks finished steps, handles both wait-registration orders, runs independent work and preserves the task when a run ends or its budget expires. | `goal_coordinator_test.dart`, `agent_host_test.dart` |
| A18–A19 | Queue persists distinct FIFO user inputs. Steer at a model boundary is labeled and applied once. A last-turn correction survives the final answer. Interrupt pauses automatic continuation. | `goal_coordinator_test.dart`, `agent_host_test.dart`, `invocation_journal_test.dart` |
| A20–A21 | The original child is recovered after a spawn interruption. Child role, model location, tools, private stores, workspace, depth and agent count are constrained by the parent. | `child_scope_test.dart`, `invocation_recovery_test.dart`, `agent_host_test.dart` |
| A22 | A second session can summarize and generate while the first awaits approval. Workers share native admission. The learning collector uses bounded deterministic extraction and requests no inference lease. | `local_agent_approval_test.dart`, `services_bridge_test.dart`, `agent_knowledge_test.dart` |
| A23–A24 | An authorized new run reads an existing process. Cancellation or revocation cleans up owned jobs. Restart preserves logs and marks unverifiable identities unknown. | `agent_shell_jobs_test.dart` |
| A25–A26 | Path traversal, symlink escape and stale writes are rejected. An actual Toolbox Editor save detects an Agent edit to the same file. | `workspace_service_test.dart`, root `test/screens/chat/workspace_editor_conflict_test.dart` |
| A27–A29 | Complete output and media can be read back from artifacts. Checkpoints retain complete call/result groups. Cancellation or failed summarization keeps the prior checkpoint intact. | `context_routing_test.dart`, `agent_host_test.dart` |
| A30 | Changing model targets recalculates the window and calls the selected endpoint. Prior effects are reused and an unapproved local-to-cloud transition is rejected. | `context_routing_test.dart`, `child_scope_test.dart` |
| A31–A32 | Scoped sources shadow deterministically. Skill revisions and plugin lifecycle survive reopening. A mobile profile retains supported components of mixed plugins. | `agent_knowledge_test.dart`, `plugin_consumer_test.dart` |
| A33–A34 | Shared initialized connections preserve independent request IDs. Cancelling one request leaves the other active. Credentials, scope and cwd partition the pool. | `mcp_connection_pool_test.dart` |
| A35–A37 | Lexical retrieval covers old rows during reindex. A deleted fact stays suppressed. Applying stale skill revisions fails, and a rolled-back version loads into a subsequent run. | `scoped_memory_provider_test.dart`, `agent_knowledge_test.dart`, `workspace_service_test.dart` |
| A38–A39 | Calendar transitions and duplicate wakes preserve occurrence identity. The notification can be retried after a restart without rerunning the model. | `agent_scheduler_reliability_test.dart`, `agent_host_test.dart` |
| A40 | Real WebSocket reconnect, cursor expiration, stalled readers, separate device subjects and client background/foreground transitions converge on the host snapshot. | `agent_gateway_test.dart`, root `integration_test/agent_remote_mobile_test.dart` |
| A41 | Signed webhook requests are deduplicated. Conflicting request IDs, expired review requests and unapproved directory disclosures are rejected. | `agent_channels_test.dart`, root `test/screens/chat/agent_channels_panel_test.dart` |
| A42 | Existing chat, terminal and migration records survive the upgrade. Chat BLoC and Editor regressions exercise their normal entry points. | `app_lib/database/test`, `app_bloc/chat/test`, `app_bloc/editor/test`, `app_lib/editor/test` |

### Independent review and recovery limits

Review found that a bound worker could request vault keys outside its configured model account or executing tool. The host now checks the key and the immutable invocation target before serving the request. Review also found a stale worker could reach part of the service bridge, a resumed spawn could lose its original child, and a role change could broaden a child's access to private knowledge or a cloud fallback. Run-bound ports now validate ownership and grants, and child creation records its identity before dispatch. The review also found a dropped last model message, a missing receipt on policy denial, an artifact linked with a turn-local call ID, and simultaneous senders able to claim one delivery. Regression tests exercise each corrected path.

The hosted protocol permits a paired reader to inspect its assigned project and artifacts and submit supported actions for desktop review. New remote document tasks pin a local model with no tools or cloud fallback. A paired device cannot start an arbitrary shell-enabled goal or approve an arbitrary external mutation. Steering a remote read attempt stops and replaces it. The paired device can resume, queue and steer an existing local-only, tool-free goal without desktop confirmation when its revision and original grant still match. Webhook supports status and reviewed directory disclosures. These limits matter when evaluating the broader remote-parity requirement.

A live host can resume observation of its own managed processes. After a host-process loss, uncertain external effects require reconciliation. An HTTP provider without retained response retrieval may require a new generation or intervention. An unacknowledged notification can be delivered twice by an external provider. The workspace policy enforces application file access and revision checks. A shell command approved by the user executes with the operating-system account's permissions.

## Running the desktop demonstrations

The desktop workflow fixture creates a temporary project with a broken configuration. The loopback provider returns model messages and tool calls. GSMLG performs the file change, launches the verification process and starts the review isolate. The fixture detaches its observer, submits a correction while shell approval is pending, waits 31 seconds before granting that invocation, then checks the resulting file, process exit, original binary artifact, review result and context checkpoint in Drift. The goal regression suite also corrupts stored artifact bytes, rejects the evidence and verifies a repaired delivery. Run from `app_lib/agent`.

```sh
flutter test --no-pub test/agent_host_test.dart --plain-name 'desktop project goal repairs, approves, rejoins, reviews and archives evidence'
flutter test --no-pub test/agent_host_test.dart --plain-name 'scheduled heartbeat survives duplicate wakes and retries only notification after restart'
```

The scheduler fixture uses two real host runs, advances its injected clock eight hours, and restarts the scheduler after the notification endpoint rejects the first delivery. It checks that the healthy occurrence produces no notification and that a later successful delivery leaves the provider request count at two.

From the repository root, run the desktop form through the macOS app executable with `flutter test --no-pub -d macos integration_test/persistent_agent_desktop_test.dart`. This test exercises the task form, project grant, isolated model request and verification result. It uses a temporary project and in-memory Drift.

## Runtime ownership and recovery

`AgentControlPlane` composes the host services without a Flutter context. MainProvider exposes the same coordinator instances to chat, task screens, automation and Gateway. A session has a unique active-run constraint. RunCoordinator claims a durable submission, checks the owner epoch and revision on commit, journals each committed transition and acknowledges the worker. Closing an observer leaves that subscription with the host. A stop command cancels through the owning coordinator.

Each goal stores the completion contract, workspace grant, current plan, required check results, activity references, budgets and command decisions. The worker can propose a revised plan and report completion. The host independently reads actual files, compares verification job signatures and streams the selected stored artifact to verify its SHA-256 digest. A missing or modified artifact fails the check. A claimed completion with failed checks or unfinished plan steps cannot settle the goal. An active shell process or child can wake a waiting goal through the durable database view. Queue creates subsequent user input. Steer supplies a labeled correction at a model boundary. Interrupt pauses the goal. Local persistent jobs store their logs and exit status. The next host process marks a former live PID unknown and preserves the evidence.

Tool dispatch binds the invocation to its run, arguments, grant and approved target. On restart, a prepared invocation can continue after revalidation. A recorded result is reused. An already-dispatched action lacking a receipt requires reconciliation. Provider response retrieval is opt-in per compatible Responses API target. Cloud data retention and cross-location fallback require explicit configuration. Native inference uses one lease per generation, including child and context requests. Child instances have distinct sessions and isolate names. Each projection preserves original tool call/result pairs and stores oversized outputs as retrievable artifacts.

### Checkpoint cost and tool concurrency

Drift schema 30 keeps the current phase, counters and metadata in the session row. The first write of a legacy session stores a base segment with the complete history and usage records. Further checkpoints append only new records. A phase change updates just the session row. After 32 segments, the next append replaces the base. Replacing or shortening an existing prefix also forces a snapshot. The host checks the previous revision and commits the row and segments in one transaction. A worker advances its saved prefix only after acknowledgement. Recovery requires every numbered segment. Stores implementing only `AgentSessionStore` retain the full JSON contract.

The runtime caches sanitized pairs and model-specific context projections for one run. Replacing an earlier message invalidates the affected suffix and any summary covering the edit. A change of inference target gets its own context budget. The provider still receives the full selected prompt.

Only batches of multiple independent built-in reads can overlap the next model request. All calls must have passed admission, one must have succeeded, and two model turns must remain. After one second the runtime can ask for additional independent reads while slower calls finish. This request consumes model budget. Set `readOverlapGrace` to `null` to disable it. A provisional answer, repeated call or mutation is discarded. The runtime waits for completion events and commits real results in call order. Recovery rebuilds pending batches from matching journal receipts. It checks a retained provisional provider response for completion and discards its content. A missing dispatch receipt still requires reconciliation.

Chat history preserves completion order. An assistant call and its tool response carry the same local `receiptId` so edits and forks can restore their pairing even if row IDs change or a response arrives late. Old transcripts use adjacent results. The provider receives the original call IDs. Discarded planning responses do not count toward the first visible token.

Within a run, reads of the same normalized file path can share access. A write waits for earlier reads and writes on that path and blocks later access until it finishes. Independent paths can progress together. Directory searches and listings cover the workspace. Shell commands and mutations with unknown scope take exclusive access. The gateway checks cancellation after waiting for a lock and again after admission. The workspace service still checks the grant, resolved target and file revision on the host.

Use `agent_run_metrics` to compare state load, encoding, commit, queue wait, context preparation, provider first frame, backend work and acknowledgement times. Stages report count, total and maximum in microseconds. They can overlap. `state_code_units` measures encoded worker payload size before the host adds revision metadata. `agent_local_admission` separates native model queue time from preparation. Neither metrics event includes prompts, arguments or results.

## Using tasks

Open a chat, select a project under Workspace, then open the flag in the chat toolbar. Enter an outcome and at least one required check. The form accepts file content, a recorded command/argument list with a successful exit, or an artifact name. Additional checks are conjunctive. The activity view shows progress and approvals, and the goal panel lists steps, evidence, pending or applied inputs, child sessions and budget limits. Extend a paused goal's budget and resume when more work is authorized.

The clock in the desktop task panel opens Automation. Scheduled checks use the selected session's workspace grant and normally start a fresh internal run. Inspect occurrences and notification delivery independently. Pair a mobile client from the host Gateway screen. The detailed transport, memory and plugin contracts are documented in [Agent knowledge and channels](agent-knowledge-and-channels.md).

### Build and platform coverage

| Target | Evidence and boundary |
| --- | --- |
| macOS desktop | The integration test builds and runs a debug Flutter app with the real task form, SQLite and host isolate. A separate normal build produces `build/macos/Build/Products/Debug/gsmlg.app`. The form test uses loopback inference. A separate native MiniCPM test loaded the bundled GGUF through the installed llama.cpp framework and returned 5 for two plus three. AppKit close/reopen was exercised with an NSWindow fixture. Orderly control-plane shutdown drained a real process and closed its socket. |
| iOS | An iPhone 17e simulator running iOS 27 opened the authenticated remote reader. The fixture exercised actual device-loopback HTTP and WebSocket traffic. Physical hardware, push delivery and cross-device TLS remain unverified. |
| Android | An isolated arm64 Android API 33 emulator installed the debug APK and ran the same mobile reader integration test. The ordinary app is built with `flutter build apk --debug --target-platform android-arm64 --no-pub`. No existing device installation or user profile was used. |
| Linux and Windows | Closing the desktop window minimizes it. Explicit Quit goes through the application shutdown path. Target-selected Flutter widgets and native handler checks on macOS exercise the control logic. Flutter requires a Linux or Windows build host for its corresponding native build. Native window-manager behavior and packaging remain unverified on both systems. |
| External services | Signed webhook, MCP HTTP/stdio and model HTTP exchanges used controlled endpoints. External webhook receivers, paid inference endpoints and deployment of TLS termination remain unverified. |

Run the mobile fixture on an isolated device with `flutter test --no-pub -d <device-id> integration_test/agent_remote_mobile_test.dart`. On the corresponding native host, run `flutter build linux --debug --no-pub` or `flutter build windows --debug --no-pub`, then run the desktop UI fixture with that device ID. For a live native-model test, set `AGENT_GGUF_PATH` and `AGENT_LLAMA_LIBRARY` to the installed model and matching native inference library before running `test/native_agent_inference_test.dart` in the agent package.

### Source and local commits

The source baseline is `e491715b`. Database and memory migration commits are `5ed65169`, `5935d4ed`, `0caf6f9c` and `ffc5b09a`. Workspace execution is in `44711325`, model and context control in `c508dded`, knowledge and MCP in `fe8b400d`, coordinator and child ownership in `526af28e`, and scheduling and Gateway in `95ab052d`. Local contract revisions and stagnant retry control are in `2bff67ef`. UI and native window controls are in `d8109d70`. Integration fixes and review regressions are in `f172b479`. Full artifact checksum verification is in `91cb27bc`. Language coverage and user-facing status translations are in `ed4827bc` and `13bd4fa2`. Run `git log --oneline e491715b..feat/persistent-agent-goals` for follow-up integration and regression commits. See [Workspace and remote access](agent-workspace-and-remote.md) for pairing, protocol, window controls and job limits and [Agent knowledge and channels](agent-knowledge-and-channels.md) for setup, versioning and delivery recovery.

### Conversation and run storage in schema 28

Run requests reference immutable, session-owned history nodes. Each appended message shares the preceding chain across runs. Older requests retain their inline decoding and retry identity. Fresh automation sessions and Gateway document sessions have an internal owner and stay out of chat history. Explicitly reusing a conversation keeps the scheduled turn visible there.

Deleting a conversation redacts its execution requests and removes replay events, history snapshots and private artifact metadata for its owned sessions. The host retries pending private artifact file deletions on startup. Files exported to a project or another user-chosen destination have their own lifetime.

The schema 28 review was verified against `30081d15` plus the working-tree fixes. The full Agent package passed 309 tests in a serial run with the bundled GGUF model and native library. The conditional disabled-build case passed in its separate three-test suite. The database, Chat BLoC, provider and Chat/Agents/Editor screen suites passed 20, 90, 6 and 124 tests respectively. The macOS desktop goal integration passed. A signed sandbox probe used the production bookmark bridge across two processes, and a vision fixture received a byte-identical PNG. The interactive folder picker and live vision-model interpretation were outside these checks.

### Verification counts before the schema 28 review fixes

| Check | Result |
| --- | --- |
| Agent package with native libraries and the bundled model enabled | 290 passed. The conditional disabled-build case was skipped here and passed separately in a three-test run with `--dart-define=GSMLG_ENABLE_LOCAL_LLM=false`. This run includes the two native title tests and actual task inference. |
| Goal, host and context recheck | After adding end-to-end artifact checksum verification, all 37 cases in the three affected suites passed, including both complete demonstrations. |
| Localization | All 14 supported ARB files contain all 109 newly introduced messages. One ICU select message translates 22 workflow states and preserves new wire values for display. |
| Database, runtime and provider | 19 database tests, 3 runtime tests and 6 provider tests passed. The database tests exercise actual Drift schema 27. |
| Chat and Editor packages | 89 Chat BLoC, 8 Editor BLoC and 8 Editor library tests passed. |
| Root Flutter screens | 272 Agents, Chat, Editor and Terminal regression cases passed together after the localization update, including three target-specific desktop window control cases. |
| Integration fixtures | macOS task form, Android remote reader and iOS remote reader passed once each in real application processes. The macOS launcher reported that it could not bring the window to the foreground. The test completed its form interaction and assertions. |
| Analyzer and formatter | All 126 changed handwritten Dart sources passed the formatter. The changed-file analyzer reported 29 Flutter deprecation infos and zero errors or warnings. Analyzing affected package sources and tests also reported zero errors or warnings. A broader directory scan included generated iOS package copies under `build/ios/SourcePackages`; those copies use language features and relative analyzer includes resolved by their native packaging environment. |

### Known boundaries for review

| Impact | Reproduction and effect |
| --- | --- |
| Medium for remote operators | Pair to a goal configured for shell tools or a cloud model and inspect its controls. The unattended resume/queue/steer capability is reserved for a local-only, tool-free goal without child delegates. Use the desktop task panel to continue a goal with broader authority. |
| Medium for recovering external effects | Stop the host after external dispatch and before the receipt. On the next start the invocation is unknown. Manual reconciliation may be necessary before work on that step can continue. |
| Low for unattended notification consumers | Lose the acknowledgement after an external receiver accepts a message. A retry may repeat that notification. Webhook consumers can deduplicate on the delivery ID. |
| Visual verification | Run the macOS integration under a background login session. LaunchServices may decline to focus the window. The native app integration exercises form inputs, but a manual visual review on all three desktops remains outstanding. |

The Agent Note **Persistent goal ownership and effect recovery in GSMLG** is scoped to this feature branch. The three repository guides and executable fixtures are the primary sources for the implementation in this checkout.
