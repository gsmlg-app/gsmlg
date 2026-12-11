# Agent memory, plugins and notification channels

## Memories and skills

In Chat, open the agent card’s menu and choose Memory. The inspector shows the scope, provenance, revision, source and index coverage of each record. Editing, disabling or deleting a memory changes its Drift record. Deleted entries retain a tombstone so processing the original transcript again respects the deletion.

Under Memory access, toggle Read and Write independently for the conversation, agent, bound workspace and global scope. Agent runs initially read all four kinds and write to the conversation, their own agent or their bound workspace. Global writes require a grant. Backfill in the inspector rebuilds the available embedding index. Exact text search remains available as older entries acquire embeddings. The host uses the active user input to recall up to three bounded observations for the run.

Agent Home’s `MEMORY.md` contains a generated section between `<!-- GSMLG:BEGIN:MEMORY -->` and `<!-- GSMLG:END:MEMORY -->`. Opening the run context rebuilds it from active agent-scoped rows. The projection is limited to 32 recent records and 24 KiB of encoded entries. Keep handwritten notes outside those markers. The model receives the handwritten section plus separately scoped, budgeted recall. Changing the generated text does not edit Drift.

The learning panel offers off, suggest and autoScoped policies. It can collect explicitly stated facts and proposed SKILL.md workflows from the conversation under review. A skill proposal needs a recorded successful check. Inspect its evidence and proposed body before applying it. Updates validate the source and current skill revision. From the version list, disable a skill or restore an earlier version. Reopening a run loads the current revision.

Runs discover skills in the workspace’s `.agents/skills`, the agent’s private `skills`, the user’s global skills directory and enabled plugins, in that order. An explicit source-qualified ID selects a shadowed skill. Use `list_skills` to see visible IDs and `read_skill` to load a body. Start a message with `$skill-name` or `$source::skill-name` to activate a skill. A unique matching description can also activate it. The host pins the selected revision and intersects its declared `allowed-tools` or `tools` with the parent run’s permissions. Without a declaration, the active skill receives the available file-read and skill-reference tools. The provider receives just those schemas. The body lists available reference paths, which `read_skill` accepts in its optional `resource` argument. The host pins UTF-8 Markdown, text, JSON and YAML documents from `references/` with the body, subject to a 16-file, 16-KiB total limit. Reading a pinned resource checks the source grant again.

## Plugin import and MCP

Open Plugins in the same inspector, select a folder and review the manifest, commands, endpoints, environment settings and credential references before importing it. The host stores the manifest and Markdown snapshot in Drift. Reviewing the manifest makes no network request and starts no process. Enabled MCP servers are discovered when an eligible run starts. A desktop stdio server runs the configured executable from its host location, with the configured arguments, working directory and environment. Its executable and scripts must remain installed on that host. Mobile capability checks report stdio separately from skills and HTTP components.

HTTP servers accept an endpoint and a map from header names to Vault references (`headerRefs`). Stdio accepts `command`, `args`, `cwd`, nonsecret `env` values and Vault-backed `envRefs`. Select Update to review a replacement. Disable or remove a plugin to stop new calls. An already dispatched call may finish. Runs keep their captured catalog, and a changed plugin revision or credential causes a later invocation on that route to fail.

The host resolves MCP credential references. Workers can request credentials for the configured inference accounts and, during an authorized first-party cloud tool call, for the service account selected by that exact invocation. Channel and other vault keys stay outside this interface.

The host pools initialized MCP connections by scope and resolved configuration. An individual cancelled or expired request sends a protocol cancellation for its own wire ID. Concurrent calls on the same connection keep their separate results. The standard tool approval policy applies to the namespaced tool and its exact arguments. Server annotations, including `readOnlyHint`, grant no permission. Cancellation after dispatch cannot establish whether the external server applied a side effect.

## Desktop schedules

In the conversation’s Automation screen, choose Once, Interval or Cron. A one-time start uses ISO 8601 with an explicit UTC offset. Cron expressions use the selected IANA time zone. Settings include active hours, catch-up after sleep, overlap, timeout, zero to three inference retries and reuse of the current conversation. A fresh private session is the default. Recent occurrences and notification status appear under each schedule.

A missed series catches up once. All retries share the original occurrence and deadline. An inference failure is eligible only before the first tool invocation. Delivery retries use the saved result, up to five attempts. Each notification has a durable claim to keep simultaneous wakes from sending it twice. A provider that accepted a message immediately before a crash may receive a retry after the claim expires.

A workspace-bound chat can request a checklist monitor with `schedule_create` and manage it with `schedule_toggle` or `schedule_delete`. Each mutation presents its arguments for local approval. Tool-created monitors inspect `HEARTBEAT.md` every 15–1440 minutes. The current agent, session and workspace grant limit subsequent changes. Deleting a schedule archives its history. Active work must be stopped before deleting its agent or source conversation.

## Desktop notification channels

Open the conversation’s Automation screen and expand Notification channels. A binding belongs to that agent, conversation and current workspace grant. Changing or revoking the grant invalidates delivery. Credentials are stored in the platform vault. Revoke a binding using its unlink button. To notify on a schedule, select the binding in Schedule notifications before saving the schedule.

**Telegram.** Add the bot token, allowed numeric Telegram user ID and allowed numeric chat ID. The desktop polls the Bot API, stores the update offset and verifies both sender and chat. Send `/status` for the latest run state or `/approvals` for pending local file-read checks. Approval buttons include a signed reference bound to the actor, session and pending invocation. Arbitrary chat messages have no execution action. Scheduled notifications use `sendMessage`. Telegram can deliver a duplicate if the host loses an acknowledgement after Telegram accepted the message. [Telegram Bot API](https://core.telegram.org/bots/api)

Send `/list_workspace` to request a listing of the bound workspace root. The equivalent webhook request uses `{"op":"list_workspace"}`. Open Notification channels on the desktop to review the destination and authorize the disclosure. Approval captures up to 24 entry names. File contents are excluded. A binding holds up to eight outstanding requests, each expiring after 15 minutes. Denying a request closes it without sending names.

**Webhook.** Add the destination URL and a signing secret of at least 16 characters. Use HTTPS or a loopback HTTP fixture. The panel shows the inbound Gateway route `POST /v1/channels/webhook/{bindingId}`. Start the local desktop Gateway to receive requests. The webhook accepts `{"op":"status"}` and `{"op":"list_workspace"}`. It sends the response asynchronously to the configured destination.

| Header | Value |
| --- | --- |
| `Idempotency-Key` | A request ID of 1–128 letters, digits, periods, underscores or hyphens |
| `X-GSMLG-Timestamp` | Unix timestamp in seconds, within five minutes of host time |
| `X-GSMLG-Signature` | Lowercase hex HMAC-SHA256 of the framed message below, using the UTF-8 signing secret |

To frame the message, concatenate the UTF-8 binding ID, a newline, the timestamp header, a newline, the idempotency key, a newline and the original body bytes. Sign those bytes before sending the request. A fresh request returns 202 after persistence. The same key and bytes return 200. Reusing a key with changed content returns 409, and invalid or stale signatures are rejected.

Outbound webhook POSTs use the same signature construction and send a stable delivery ID in both the Idempotency-Key header and JSON body. A successful response can include `{"id":"receiver-message-id"}` or an `X-Request-Id` header. The host saves the result before sending and retries failed deliveries up to five times. A receiver can deduplicate requests by the delivery ID. Keep the desktop host running for publication and polling. Local protocol tests exercise both transports without contacting a user account.
