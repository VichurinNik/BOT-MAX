"""Local transfer tests with fake encrypted bytes and no SSH connection."""
from contextlib import contextmanager
import hashlib
import io
import os
from pathlib import Path
import tempfile
import unittest

from copy_backup import pull, receive, stream_latest


class CopyBackupTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.files = self.root / "source"
        self.files.mkdir()
        self.dest = self.root / "destination"
        self.name = "shop-20261229T102000Z-XX9aBcDe.dump.age"
        self.payload = b"age-encryption.org/v1\n" + bytes(range(256)) * 300
        (self.files / self.name).write_bytes(self.payload)

    @contextmanager
    def stream(self):
        buf = io.BytesIO()
        stream_latest(self.files, buf)
        buf.seek(0)
        yield buf

    def test_select_latest_complete_copy_and_repeat(self):
        older = self.files / "shop-20261229T101000Z.dump.age"
        older.write_bytes(b"age-encryption.org/v1\nolder")
        os.utime(older, (1500000000, 1500000000))
        (self.files / ".partial.a").write_bytes(b"unfinished")
        (self.files / "other.dump.age").write_bytes(b"wrong file")
        with self.stream() as src:
            result = receive(src, self.dest)
        self.assertEqual(result.name, self.name)
        self.assertEqual(result.read_bytes(), self.payload)
        with self.stream() as src:
            self.assertEqual(receive(src, self.dest), result)
        self.assertEqual(list(self.dest.iterdir()), [result])

    def test_failed_ssh_never_publishes_even_with_all_bytes(self):
        with self.stream() as src, self.assertRaises(ValueError):
            receive(src, self.dest, finish=lambda: 255)
        self.assertEqual(list(self.dest.iterdir()), [])

    def test_legacy_filename_is_supported(self):
        legacy = self.files / "shop-20261229T101000Z.dump.age"
        (self.files / self.name).rename(legacy)
        with self.stream() as src:
            self.assertEqual(receive(src, self.dest).name, legacy.name)

    def test_bad_transfer_never_published(self):
        with self.stream() as src:
            raw = src.read()
        for bad in [raw[:-1], raw + b"extra", raw[:-1] + b"!", raw.replace(self.name.encode(), b"../oops")]:
            with self.assertRaises(ValueError):
                receive(io.BytesIO(bad), self.dest)
            self.assertFalse(any(self.dest.glob("*")))

    def test_no_overwrite(self):
        self.dest.mkdir()
        original = self.dest / self.name
        original.write_bytes(b"keep")
        with self.stream() as src, self.assertRaises(FileExistsError):
            receive(src, self.dest)
        self.assertEqual(original.read_bytes(), b"keep")

    def test_reject_plaintext_even_with_valid_checksum(self):
        data = b"ordinary dump"
        header = f"{self.name} {len(data)} {hashlib.sha256(data).hexdigest()}\n".encode()
        with self.assertRaises(ValueError):
            receive(io.BytesIO(header + data), self.dest)

    def test_no_complete_copy(self):
        (self.files / self.name).unlink()
        with self.assertRaises(FileNotFoundError):
            stream_latest(self.files, io.BytesIO())

    def test_refuse_repository_before_connecting(self):
        (self.root / ".git").mkdir()
        with self.assertRaisesRegex(ValueError, "outside Git"):
            pull('invalid.example', self.dest)

    def test_no_ssh_options_in_address(self):
        with self.assertRaises(ValueError):
            pull('-v', self.dest)


if __name__ == "__main__":
    unittest.main()
