import json
import os
import socket
import subprocess
import threading
import unittest
from unittest.mock import patch

import run


class AndroidRunnerTest(unittest.TestCase):
    def test_requires_https_origin(self):
        self.assertEqual(run.validate_origin("https://test.invalid:444/"),
                         "https://test.invalid:444/")
        for origin in ("http://test.invalid", "https://test.invalid/api",
                       "https://user@test.invalid", "https://test.invalid?query"):
            with self.subTest(origin=origin), self.assertRaises(ValueError):
                run.validate_origin(origin)

    def test_empty_real_device_only(self):
        for invalid in ("", "package:com.example.app", "Error: access denied",
                        "package:android\npackage:org.gsmlg.app"):
            with self.subTest(packages=invalid), patch.object(
                    run, "adb", side_effect=["device", "", invalid]
            ), self.assertRaises(ValueError):
                run.check_device("device")
        with patch.object(run, "adb", side_effect=["device", "1"]), self.assertRaises(ValueError):
            run.check_device("device")
        with patch.object(run, "adb", side_effect=["device", "0", "package:android"]):
            run.check_device("device")

    def test_handoff_requires_exact_nonce(self):
        for challenge in ("a" * 64, "b" * 64):
            with self.subTest(challenge=challenge), socket.socket() as listener:
                listener.bind(("127.0.0.1", 0))
                listener.listen(1)
                event = threading.Event()
                with socket.create_connection(listener.getsockname(), timeout=2) as client:
                    client.sendall((challenge + "\n").encode())
                    run.handoff(listener, "a" * 64, {"data": "test"}, event)
                    body = client.makefile("rb").read()
                if challenge.startswith("a"):
                    self.assertTrue(event.is_set())
                    self.assertEqual(json.loads(body), {"data": "test"})
                else:
                    self.assertFalse(event.is_set())
                    self.assertEqual(body, b"")

    def test_flutter_failure_cleans_up_only_own_reverse_and_strips_secrets(self):
        def fail_build(command, **kwargs):
            self.assertEqual(command[0], "flutter")
            self.assertNotIn("GSMLG_BACKEND_TEST_PASSWORD", os.environ)
            self.assertNotIn("GSMLG_BACKEND_TEST_EMAIL", os.environ)
            self.assertNotIn("fixture-password", " ".join(command))
            raise subprocess.CalledProcessError(1, ["flutter"])

        with patch.dict(os.environ, GSMLG_BACKEND_TEST_EMAIL="fixture@example.org",
                        GSMLG_BACKEND_TEST_PASSWORD="fixture-password"), \
                patch("sys.argv", ["run.py", "--device", "device",
                                   "--origin", "https://test.invalid", "--model", "test"]), \
                patch.object(run, "check_device"), patch.object(run, "adb") as adb, \
                patch.object(run.subprocess, "run", side_effect=fail_build), \
                patch.object(run.threading.Thread, "start"), patch("sys.stderr"):
            self.assertEqual(run.main(), 1)
        setup, teardown = adb.call_args_list
        self.assertEqual(setup.args[:3], ("device", "reverse", "--no-rebind"))
        self.assertEqual(teardown.args, ("device", "reverse", "--remove", setup.args[3]))


if __name__ == "__main__":
    unittest.main()
