import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch

import check


class TestChecks(unittest.TestCase):
    def test_inventory(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for i, name in enumerate(
                (
                    "shop-20261229T221504Z-ABC123.dump.age",
                    "shop-20261229T221504Z.dump.age",
                    ".partial.foo",
                    "shop-20261229T222200Z.dump.age",
                )
            ):
                p = root / name
                p.write_bytes(
                    b"age-encryption.org/v1\n" + b"x" * 200 if i != 3 else b"bad"
                )
                os.utime(p, (1800000000 + i,) * 2)
            self.assertEqual(
                check.inventory(root, 1800000100), ([1800000001, 1800000000], 1)
            )
            self.assertEqual(len(list(root.iterdir())), 4)

    def test_preview(self):
        now = 1800000000
        stamps = [now - d * check.DAY for d in (0, 1, 2, 4, 4.01, 40, 41, 200)]
        self.assertEqual(check.retention(stamps, now), 5)

    def test_missing_and_stale(self):
        with (
            patch.object(
                check.shutil, "disk_usage", return_value=MagicMock(free=2**32)
            ),
            patch.object(check.time, "time", return_value=9000),
        ):
            for times, expected in (([], False), ([3000], False), ([8900], True)):
                with patch.object(check, "inventory", return_value=(times, 0)):
                    self.assertEqual(check.backups(), expected)

    def test_api_must_require_login(self):
        with (
            patch.object(check.socket, "create_connection"),
            patch.object(check.ssl, "create_default_context") as ctx,
            patch.object(check.http.client, "HTTPSConnection") as conn,
        ):
            ctx.return_value.wrap_socket.return_value.getpeercert.return_value = {
                "notAfter": "Jan 01 00:00:00 2040 GMT"
            }
            resp = conn.return_value.getresponse.return_value
            resp.status = 401
            self.assertTrue(check.endpoint("test.invalid", 443, "/"))
            resp.status = 200
            self.assertFalse(check.endpoint("test.invalid", 443, "/"))
            resp.read.return_value = b'{"mode":"mock"}'
            self.assertFalse(check.endpoint("localhost", 8443, "/health/ready"))


if __name__ == "__main__":
    unittest.main()
