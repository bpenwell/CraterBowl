"""Exercise the real CI installer against a local release-asset fixture."""

from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from threading import Thread
import unittest
from zipfile import ZipFile, ZipInfo


INSTALLER = Path(__file__).resolve().parents[1] / "scripts/install_ci_godot.sh"


def godot_archive():
    buffer = BytesIO()
    executable = ZipInfo("Godot_v4.3-stable_linux.x86_64")
    executable.create_system = 3
    executable.external_attr = 0o100755 << 16
    with ZipFile(buffer, "w") as archive:
        archive.writestr(executable, "#!/bin/sh\nprintf 'Godot fixture\\n'\n")
    return buffer.getvalue()


class ReleaseAssetHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.server.attempts[self.path] += 1
        if self.path == "/transient.zip" and self.server.attempts[self.path] > 1:
            self.send_response(200)
            self.end_headers()
            self.wfile.write(self.server.archive)
        else:
            self.send_error(403)

    def log_message(self, _format, *args):
        pass


class GodotDownloadTest(unittest.TestCase):
    def setUp(self):
        self.temp = Path(self.enterContext(TemporaryDirectory()))
        self.server = self.enterContext(ThreadingHTTPServer(("127.0.0.1", 0), ReleaseAssetHandler))
        self.server.attempts = Counter()
        self.server.archive = godot_archive()
        thread = Thread(target=self.server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(self.server.shutdown)

    def install(self, path):
        url = f"http://127.0.0.1:{self.server.server_port}{path}"
        env = os.environ | {
            "RUNNER_TEMP": str(self.temp),
            "NO_PROXY": "127.0.0.1",
            "no_proxy": "127.0.0.1",
        }
        return subprocess.run(
            ["bash", str(INSTALLER), url], env=env, capture_output=True, text=True, timeout=20,
        )

    def test_one_http_403_then_success(self):
        result = self.install("/transient.zip")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.server.attempts["/transient.zip"], 2)
        self.assertEqual(subprocess.check_output([self.temp / "godot"], text=True), "Godot fixture\n")

    def test_persistent_http_403(self):
        result = self.install("/persistent.zip")
        self.assertEqual(result.returncode, 22, result.stderr)
        self.assertEqual(self.server.attempts["/persistent.zip"], 4)
        self.assertIn("403", result.stderr)
        self.assertIn("Godot 4.3 download failed (exit 22)", result.stderr)
        self.assertFalse((self.temp / "godot").exists())


if __name__ == "__main__":
    unittest.main()
