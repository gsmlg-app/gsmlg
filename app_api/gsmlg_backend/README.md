# GSMLG Backend client

The native app uses this package for device sessions, service and model discovery, account usage and opt-in HTTP WHOIS. Model generation uses the existing agent transport, with a short-lived bearer resolved for the active account at request time. Local models, direct Backplane and direct WHOIS continue to work without a GSMLG account.

## Connect a device

1. Open Settings → GSMLG Backend. Enter an HTTPS origin without a path. For a local development server the client also accepts HTTP on loopback.
2. Sign in with the App email and password, or register on a server that explicitly permits it. Each login creates an independently revocable device.
3. Refresh the account overview to load available models, service capabilities and usage. Choose a GSMLG Backend model in the agent model picker for streaming chat.
4. Enable cloud WHOIS only if you want the toolbox to send queries to this server. Other connections stay independent.
5. If offered, select DNS records, IP location or Extract image text. The dialog displays the destination. Only the Send action submits the query or selected file. PNG/JPEG images up to 3 MiB go to the configured server and its upstream vision model, including any image metadata. The client never retries an upload automatically. These tools are independent of the existing on-device IP database.
6. Review signed-in devices and revoke old sessions. Sign out on the current device to erase its vault entry.

## Session boundaries

Use one client per origin with a shared, serialized vault entry. Store the complete session in secure storage. Store only non-secret profile data in preferences. Never persist the access token in an agent definition, URL, chat transcript or log. The API client does not follow redirects and the model provider validates the selected origin and account. Refresh tokens are single use. A revoked or expired refresh token requires sign-in again.

The mobile connection uses Chat Completions. On the server the same scope can also authorize stateless Responses requests. Stored response recovery is not available on that endpoint. Existing direct-provider settings remain independent.

## Validation

See the [Android acceptance guide](../../docs/backend-android.md) for a dedicated device. Run `dart test` in this package after resolving the workspace. Tests start a local HTTP server and exercise the device and session contract. The Auth, WHOIS and agent packages contain separate integration tests. The server contract is documented in [gsmlg-app-backend](https://github.com/gsmlg-dev/gsmlg-app-backend/tree/main/docs/mobile).
