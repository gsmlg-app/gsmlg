"""Run one live GSMLG Backend check on an empty Android test device."""

import argparse
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import threading
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[2]
PACKAGE = "org.gsmlg.app"


def validate_origin(value):
    url = urlsplit(value)
    if (url.scheme != "https" or not url.hostname or url.username is not None
            or url.path not in ("", "/") or url.query or url.fragment
            or any(ch.isspace() for ch in value) or "\\" in value
            or url.port == 0):
        raise ValueError("Supply an HTTPS origin without a path or credentials.")
    return value


def adb(serial, *args):
    return subprocess.run(
        ["adb", "-s", serial, *args], check=True, timeout=20,
        capture_output=True, text=True,
    ).stdout.strip()


def check_device(serial):
    if not serial or serial.startswith("-") or serial == "all":
        raise ValueError("Supply one exact Android device serial.")
    if adb(serial, "get-serialno") != serial:
        raise ValueError("Unexpected Android device serial.")
    if serial.startswith("emulator-") or adb(
            serial, "shell", "getprop", "ro.kernel.qemu") == "1":
        raise ValueError("This acceptance run requires a physical Android device.")
    # Flutter installation retries and driver teardown may uninstall a package.
    # Include uninstalled packages with retained data and fail closed on errors.
    packages = set(adb(serial, "shell", "pm", "list", "packages", "-u").splitlines())
    if "package:android" not in packages or any(
            not line.startswith("package:") for line in packages):
        raise ValueError("Unable to verify the device package list.")
    if f"package:{PACKAGE}" in packages:
        raise ValueError(f"Refusing to replace {PACKAGE}. Use an empty test device.")


def handoff(listener, nonce, config, delivered):
    try:
        connection, _ = listener.accept()
        with connection:
            connection.settimeout(10)
            with connection.makefile("rb") as stream:
                challenge = stream.readline(66)
            if not secrets.compare_digest(challenge, (nonce + "\n").encode()):
                return
            connection.sendall(json.dumps(config).encode())
            delivered.set()
    except OSError:
        return


def run(serial, config):
    check_device(serial)
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        port = listener.getsockname()[1]
        target = f"tcp:{port}"
        nonce = secrets.token_hex(32)
        delivered = threading.Event()
        adb(serial, "reverse", "--no-rebind", target, target)
        try:
            threading.Thread(
                target=handoff, args=(listener, nonce, config, delivered), daemon=True,
            ).start()
            subprocess.run([
                "flutter", "test", "--no-pub", "-d", serial,
                f"--dart-define=GSMLG_FIXTURE_PORT={port}",
                f"--dart-define=GSMLG_FIXTURE_NONCE={nonce}",
                "integration_test/backend_android.dart",
            ], cwd=ROOT, check=True, timeout=1800)
            if not delivered.is_set():
                raise ValueError("Test did not consume the configuration.")
        finally:
            adb(serial, "reverse", "--remove", target)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True, help="exact adb serial")
    parser.add_argument("--origin", required=True, help="HTTPS backend origin")
    parser.add_argument("--model", required=True, help="exact model ID")
    parser.add_argument("--whois", action="store_true", help="also query example.org")
    args = parser.parse_args()
    # Neither adb nor Flutter, Gradle or the APK need build-time credentials.
    email = os.environ.pop("GSMLG_BACKEND_TEST_EMAIL", "").strip()
    password = os.environ.pop("GSMLG_BACKEND_TEST_PASSWORD", "")
    if not email or not password or not args.model.strip():
        parser.error("Provide a test email, password and model ID.")
    try:
        run(args.device, {
            "origin": validate_origin(args.origin), "model": args.model.strip(),
            "email": email, "password": password, "whois": args.whois,
        })
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        message = str(error) if isinstance(error, ValueError) else type(error).__name__
        print(f"Android acceptance failed. {message}", file=sys.stderr)
        return 1
    print("Android GSMLG Backend acceptance passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
