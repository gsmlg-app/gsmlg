# Android acceptance for GSMLG Backend

This opt-in check uses the App's real `BackendSession`, `BackendClient` and
`RemoteLlmRepository` over the device network. It sends one chat request to
the configured upstream. Provider charges and account request limits apply.

## Device and account

Use an **empty, dedicated Android test device** with USB debugging enabled.
Flutter can uninstall the target package during installation retries or cleanup.
This repository has a [previous data-loss report](embedded-conversation-titles.md#qualification-record).
The runner checks the selected serial and refuses to proceed if Android lists
`org.gsmlg.app`, including retained package data. Never run this fixture directly
over a personal installation. The runner does not clear app data or remove an
existing app to make a check pass.

Use a trusted workstation with Python 3.10+, Flutter, Android SDK, JDK 21 and
`adb` on PATH. Use a full checkout with the normal Android build assets. Run
`python3 tools/conversation_title/prepare.py --download` and `melos run prepare`
as for CI. The runner uses the prepared workspace with `--no-pub`.

Use a dedicated low-quota App account already enrolled on the target service.
Leave registration disabled. No console credentials or upstream API key are
required. Use a model permitted for that account which supports streaming Chat
Completions and sends usage when requested. Keep the account idle elsewhere
during acceptance so the usage deltas correspond to this run.

## Run

Set `GSMLG_BACKEND_TEST_EMAIL` and `GSMLG_BACKEND_TEST_PASSWORD` through your
secret manager in the runner's environment. From the repository root, supply
the exact serial from `adb devices`, the HTTPS origin and the full model ID.

```sh
python3 tools/backend_android/run.py --device "$DEVICE_SERIAL" \
  --origin "$BACKEND_ORIGIN" --model "$MODEL_ID"
```

Add `--whois` to send an opt-in lookup for `example.org`. By default, the
fixture checks that cloud lookup is disabled and sends no lookup request.

The launcher removes the account variables before spawning adb and Flutter.
It sends configuration once through a loopback socket forwarded by
`adb reverse`. Only the port and a per-run nonce are included in the debug
build. Treat the build machine, its process list and test device as trusted
during the run. The launcher removes its own forwarding rule on exit.
Preferences and vault data stay in memory. The fixture does not exercise
Android Keystore persistence, the full UI or Play release signing.

## Pass criteria

- Login creates a device. Early refresh rotates both credentials on the same
  device. The device list includes it and model discovery returns the chosen ID.
- The stream contains visible text and reaches the terminal event. The test
  allows 120 seconds for generation, with at most 128 requested output tokens.
- Both cumulative requests and tokens increase within five usage checks.
  Counters may update asynchronously. The test never replays the generation.
- Logout erases the local session. The server rejects the old access and refresh
  credentials. If the device loses connectivity during cleanup, revoke any
  remaining `Android acceptance` session from another signed-in device.

Run `python3 -B -m unittest discover -s tools/backend_android` for the host-side
runner checks. These do not contact the Android device or the backend.
