import tempfile
import unittest
from datetime import UTC, datetime, timedelta
from pathlib import Path
from unittest.mock import patch

import renew


class RenewalTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.now = datetime.now(UTC)
        crt, key = renew.issue(cls.now - timedelta(days=65))
        cls.old = (crt, key, crt)
        crt, key = renew.issue(cls.now)
        cls.new = (crt, key, crt)

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.history = self.root / "history"
        self.history.mkdir()
        self.paths = [self.root / p.name for p in (renew.CERT, renew.KEY, renew.TRUST)]
        for p, data in zip(self.paths, self.old, strict=True):
            p.write_bytes(data)
        for label, value in zip(("CERT", "KEY", "TRUST"), self.paths, strict=True):
            self.enterContext(patch.object(renew, label, value))
        self.enterContext(patch.object(renew, "cmd", return_value=""))
        self.enterContext(patch.object(renew, "sync_dir"))
        self.activate = self.enterContext(patch.object(renew, "activate"))

    def read(self):
        return tuple(p.read_bytes() for p in self.paths)

    def rotate(self):
        renew.rotate(self.history, "shop.invalid", self.old, self.new)

    def test_real_tls(self):
        import http.server
        import ssl
        import threading

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(401)
                self.end_headers()

        self.rotate()
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(renew.CERT, renew.KEY)
        with http.server.HTTPServer(("127.0.0.1", 0), Handler) as server:
            server.socket = ctx.wrap_socket(server.socket, server_side=True)
            thread = threading.Thread(target=server.handle_request, daemon=True)
            thread.start()
            renew.endpoint("localhost", server.server_port)
            thread.join(3)
            self.assertFalse(thread.is_alive())

    def test_expiry(self):
        threshold = self.now + timedelta(days=30)
        self.assertLess(renew.validate(*self.old), threshold)
        self.assertGreater(renew.validate(*self.new), threshold)

    def test_wrong_trust(self):
        with self.assertRaises(RuntimeError):
            renew.install((self.new[0], self.new[1], self.old[2]))
        self.assertEqual(self.read(), self.old)

    def test_wrong_key(self):
        with self.assertRaises(RuntimeError):
            renew.install((self.new[0], self.old[1], self.new[2]))
        self.assertEqual(self.read(), self.old)

    def test_success(self):
        self.rotate()
        self.assertEqual(self.read(), self.new)
        self.assertFalse((self.history / "pending").exists())
        self.activate.assert_called_once()
        saved = next(self.history.glob("previous-*"))
        self.assertEqual(
            tuple((saved / p.name).read_bytes() for p in self.paths), self.old
        )

    def test_failed_activation(self):
        self.activate.side_effect = [RuntimeError("test"), None]
        with self.assertRaises(RuntimeError):
            self.rotate()
        self.assertEqual(self.read(), self.old)
        self.assertFalse((self.history / "pending").exists())

    def test_partial_write(self):
        original = renew.replace

        def fail(path, data):
            if path == renew.KEY and data == self.new[1]:
                raise OSError("test")
            original(path, data)

        with patch.object(renew, "replace", fail), self.assertRaises(OSError):
            self.rotate()
        self.assertEqual(self.read(), self.old)

    def test_interrupted(self):
        self.activate.side_effect = KeyboardInterrupt()
        with self.assertRaises(KeyboardInterrupt):
            self.rotate()
        self.assertTrue((self.history / "pending").exists())
        self.activate.side_effect = None
        renew.restore(self.history, "shop.invalid")
        self.assertEqual(self.read(), self.old)

    def test_failed_recovery_retains_marker(self):
        self.activate.side_effect = RuntimeError("test")
        with self.assertRaises(RuntimeError):
            self.rotate()
        self.assertEqual(self.read(), self.old)
        self.assertTrue((self.history / "pending").exists())


if __name__ == "__main__":
    unittest.main()
