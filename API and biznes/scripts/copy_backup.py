"""Pull one completed encrypted archive from the shop VPS via verified OpenSSH."""

import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile

ARCHIVE = re.compile(r"shop-[0-9]{8}T[0-9]{6}Z(?:-[a-zA-Z0-9]{6,12})?\.dump\.age")
MAGIC = b"age-encryption.org/v1\n"
LIMIT = 2 * 1024**3


def digest(stream):
    result = hashlib.sha256()
    for chunk in iter(lambda: stream.read(1024 * 256), b""):
        result.update(chunk)
    return result.hexdigest()


def stream_latest(directory, output):
    # Runs on the source host. Only regular, completed shop archives qualify.
    candidates = [
        f for f in directory.iterdir()
        if ARCHIVE.fullmatch(f.name) and stat.S_ISREG(f.lstat().st_mode)
    ]
    if not candidates:
        raise FileNotFoundError("No complete shop backups")
    latest = max(candidates, key=lambda p: (p.stat().st_mtime_ns, p.name))
    with os.fdopen(os.open(latest, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0)), "rb") as src:
        length = os.fstat(src.fileno()).st_size
        if not 0 < length <= LIMIT or src.read(len(MAGIC)) != MAGIC:
            raise ValueError("Unexpected archive format or size")
        src.seek(0)
        header = f"{latest.name} {length} {digest(src)}\n"
        src.seek(0)
        output.write(header.encode("ascii"))
        shutil.copyfileobj(src, output)


def receive(source, directory, finish=lambda: 0):
    header = source.readline(256).decode("ascii")
    parts = header.rstrip("\n").split(" ")
    if len(parts) != 3 or not header.endswith("\n"):
        raise ValueError("No backup header")
    name, length, checksum = parts
    if not ARCHIVE.fullmatch(name) or not re.fullmatch("[0-9a-f]{64}", checksum):
        raise ValueError("Unexpected archive name or digest")
    if not length.isdecimal() or not 0 < int(length) <= LIMIT:
        raise ValueError("Unexpected archive size")
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    target = directory / name
    with tempfile.NamedTemporaryFile(dir=directory, suffix=".partial", delete=False) as tmp:
        partial = Path(tmp.name)
    try:
        remaining = int(length)
        actual = hashlib.sha256()
        with partial.open("wb") as file:
            while remaining:
                chunk = source.read(min(remaining, 256 * 1024))
                if not chunk:
                    raise ValueError("Incomplete transfer")
                file.write(chunk)
                actual.update(chunk)
                remaining -= len(chunk)
            file.flush()
            os.fsync(file.fileno())
        if source.read(1) or finish() or actual.hexdigest() != checksum:
            raise ValueError("SSH or checksum verification failed")
        with partial.open("rb") as file:
            if file.read(len(MAGIC)) != MAGIC:
                raise ValueError("Not an age archive")
        try:
            # Atomically publish without replacing an earlier, verified archive.
            if os.name == 'nt':
                # Windows rename fails if the destination exists, including on FAT drives.
                os.rename(partial, target)
            else:
                os.link(partial, target)
        except FileExistsError:
            if target.is_symlink() or not target.is_file():
                raise
            with target.open("rb") as existing:
                if digest(existing) != checksum:
                    raise FileExistsError("A different local file has the same name") from None
        return target
    finally:
        partial.unlink(missing_ok=True)


def pull(server, directory):
    if not re.fullmatch(r"(?:[a-zA-Z0-9_][a-zA-Z0-9_.-]*@)?[a-zA-Z0-9][a-zA-Z0-9_.-]*", server):
        raise ValueError("Use an SSH host or user@host")
    destination = directory.resolve()
    if any((p / ".git").exists() for p in (destination, *destination.parents)):
        raise ValueError("Choose a directory outside Git repositories")
    command = [
        "ssh", "-T", "-o", "StrictHostKeyChecking=yes", "-o", "ForwardAgent=no",
        "-o", "ConnectTimeout=12", "-o", "ServerAliveInterval=20",
        "-o", "ServerAliveCountMax=3", server, "python3 -I - --serve",
    ]
    # No install or writes on the VPS. SSH reads this file as the remote script.
    with Path(__file__).open("rb") as script:
        with subprocess.Popen(command, stdin=script, stdout=subprocess.PIPE) as ssh:
            try:
                return receive(ssh.stdout, directory, ssh.wait)
            except BaseException:
                if ssh.poll() is None:
                    ssh.terminate()
                raise


if __name__ == "__main__":
    if sys.argv[1:] == ["--serve"]:
        stream_latest(Path("/opt/sausage-secrets/backups"), sys.stdout.buffer)
    else:
        parser = argparse.ArgumentParser(description=__doc__)
        parser.add_argument("server", help="user@host or SSH alias")
        parser.add_argument("--to", type=Path, default=Path.home() / "SausageShopArchives")
        args = parser.parse_args()
        try:
            print("SHA-256 OK:", pull(args.server, args.to))
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            raise SystemExit(f"Backup not saved: {error}") from None
