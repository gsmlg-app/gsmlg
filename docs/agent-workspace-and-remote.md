# Agent workspace and remote access

## Select a project

Open a conversation and select **Workspace** from its toolbar. On desktop, **Choose project folder** grants that conversation access to the selected directory. The panel shows the host and root, applicable project instructions, files, artifacts and retained processes. On iOS and Android, **Use app workspace** selects an application-owned directory for the agent.

On macOS the picker saves an app-scoped bookmark so the host can reopen the project after relaunch. If macOS can no longer resolve the grant, open **Workspace** and select the original folder again.

- Open a text file to inspect or edit it. The editor and Agent file tools check the revision observed at read time. If another writer changes the file, reopen it and review both versions before saving. Large previews are read-only.
- Use **git status** and **git diff** to inspect a desktop project. The diff includes staged and working-tree changes. Git queries have time and output limits.
- Select an artifact to preview it. On desktop, the download action writes a new file at a location you select. Artifact records keep the originating agent, session, workspace, run and tool invocation.
- Disconnecting or replacing a workspace invalidates its grant. Project tools resolve existing ancestors and check symbolic links before accessing paths. Managed Agent Home, skill and artifact storage use a private directory under application support.

## Watch a desktop job

Open **Workspace** and expand a process to see its command, status, recent stdout and stderr, and recorded exit code. The input field sends a line to a running job. **Stop** targets the live process owned by the host.

| Lifetime | Ownership |
| --- | --- |
| Run | The default for an ordinary shell command. Finishing or cancelling the run cleans up its sessions. |
| Task | An authorized subsequent run of the same active goal can continue reading or writing the job. Goal cleanup stops it. |
| Session | Enable the session job switch before requesting this lifetime. The job can outlive its originating run. Revoking this permission or disconnecting the workspace stops the corresponding live jobs. |

Output is stored in ordered chunks with a cursor and a 32 MiB cap per retained job. After an unexpected host exit, the next host retains the old log and marks an unfinished job **Unknown** before it resumes goals waiting for that job. A stored identifier cannot signal or reconnect to a process.

| Platform | Close and restore | Explicit shutdown |
| --- | --- | --- |
| macOS | Close hides the primary window. Click the Dock icon to reopen it. | Choose **Quit** from the application menu or press **⌘Q**. |
| Linux | Close minimizes the main window. Restore it from the desktop window list or task switcher. | Choose **Quit** in the Agents toolbar or press **Ctrl+Q**. |
| Windows | Close minimizes the main window. Restore it from the taskbar or **Alt+Tab**. | Choose **Quit** in the Agents toolbar or press **Ctrl+Q**. |

Explicit shutdown awaits the Gateway, scheduler, agent runtime and owned processes. On mobile, local conversations and app-directory work run in the foreground. Use a desktop host for persistent jobs and schedules.

## Pair a remote device

1. On the desktop, select the conversation and grant its project under **Workspace**. Open **Agent Gateway** and select **Host on this computer**.
2. Choose a listening port and turn the host on. The Gateway starts disabled and binds to IPv4 loopback. For another device, use an HTTPS reverse proxy or a protected tunnel terminating on the device's loopback. Keep TLS certificate verification enabled on HTTPS endpoints.
3. Enter a device name and choose **Pair device**. Copy the displayed credential to the intended device. Each credential belongs to the selected agent, session and workspace grant.
4. On the client, open **Agents → Remote host**. Enter the endpoint and device credential, then connect. The screen identifies the remote host and the granted session. Both ends store credentials in their platform vaults.
5. From the desktop pairing screen, disconnect a device to revoke its access. On the client, **Disconnect** removes the saved connection. Closing a client view or losing the network leaves host-owned work running.

## Read, schedule and review

The remote project browser uses the host's workspace file policy. Open a directory or file, or preview an artifact. To ask about a particular document, select it, enter a task message and choose **Start task** or **Queue for later**. The host displays the requested action for local review. The read-task profile captures a bounded excerpt and uses the locally selected on-device model with an empty tool allowlist and cloud fallback disabled. Each approved document question runs in a private session. The paired conversation authorizes access, and the requesting device can read the answer from its run.

The remote view shows run status, responses, tasks, pending approvals, artifacts, schedules and submitted requests. It can request a stop or steering change for its own read task. To steer an active read task, the host stops that run and submits the revised question as a new bounded run. A failed or cancelled original read task can be resubmitted using its approved source and prompt. For a bound persistent goal, pause, interrupt and cancel use the goal revision selected by the client. A changed revision requires a fresh request.

To prepare an existing goal for unattended control, choose an on-device model with cloud fallback disabled and no fallback models. In the agent editor, switch off **All tools** and leave the tool selection empty before creating the goal. Keep the child-agent selection empty. Pair the client to that goal’s session and current workspace grant. The task menu then offers **Resume**, **Queue for later** and, during an active run, **Steer current task**. The host stores these commands directly after checking the grant, model, tool policy and goal revision in its transaction. The original verification, budget and file permissions continue to apply. Starting a new document task or requesting another file disclosure for inference still requires local confirmation.

Host confirmation also applies to schedule creation and changes. Remote-created schedules pin the session and workspace grant and use the local, tool-free profile. The paired device can enable, disable or archive its own eligible schedules. For a pending file-read approval, the host displays the recorded tool and path before resolving the approval. Other affirmative tool decisions belong in the desktop tool inspector.

## Protocol and recovery

| Interface | Behavior |
| --- | --- |
| `GET /v1/snapshot` | Returns an atomic scoped projection and event cursor. Collection endpoints include `agents`, `sessions`, `workspaces`, `tasks`, `runs`, `approvals`, `artifacts`, `schedules` and `requests`. |
| `GET /v1/files?kind=list&path=.` | Lists a bounded directory. Use `kind=read` for a text preview. |
| `GET /v1/artifacts/{id}` | Streams the authorized artifact bytes. |
| `POST /v1/requests` | Accepts a typed request and client-generated id. Approval is a separate desktop action. Repeating the same id and payload returns the recorded state. A different payload with that id conflicts. |
| `WS /v1/events?after={cursor}` | Returns a snapshot projection with events newer than the cursor. A cursor outside the 128-event window triggers a reset with the current snapshot. Each observer acknowledges the cursor before its next frame. |

Send the paired credential as an HTTP Bearer header on API calls and WebSocket upgrades. Server-side binding selects the owner. Query parameters and request bodies cannot select a different owner. Unconfirmed requests expire after 15 minutes. If the host stops while applying a request and the outcome cannot be confirmed, the receipt records **Unknown** on the next Gateway start.

The mobile client suspends observation in the background and restores it on return. It deduplicates event cursors across reconnects and retains retry identity for a submitted intent whose response was lost. The local webhook route uses the channel's independent signature and subject checks. [Agent knowledge and channels](agent-knowledge-and-channels.md)

## Verification entry points

- `app_lib/agent/test/workspace_service_test.dart` and `app_lib/agent/test/agent_shell_jobs_test.dart` exercise real temporary project files, Git, bound tool dispatch, job ownership and recovery.
- `test/screens/chat/workspace_editor_conflict_test.dart` exercises a real Toolbox editor save racing an Agent edit. `workspace_jobs_panel_test.dart` exercises reopening a recovered job's output.
- `app_lib/agent/test/agent_gateway_test.dart` runs a real loopback server and client against temporary files and an isolated database, including slow observers, reconnect, expired cursors, request replay, narrow approvals and schedules.
- `test/screens/chat/agent_gateway_screen_test.dart` covers the remote host UI. `integration_test/agent_remote_mobile_test.dart` exercises the remote client on a mobile target with a local protocol fixture.
