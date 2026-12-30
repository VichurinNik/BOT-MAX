"""Rotate the three localhost TLS files on the sausage-test host. Default: dry run."""

import argparse
import http.client
import ipaddress
import json
import os
import re
import socket
import ssl
import stat
import subprocess
import sys
import tempfile
import time
from datetime import UTC, datetime, timedelta
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID

HOME = Path("/opt/sausage-secrets")
CERT = HOME / "tls.crt"
KEY = HOME / "tls.key"
TRUST = Path("/etc/caddy/sausage-api.crt")
CONFIG = TRUST.parent / "Caddyfile"
HISTORY = HOME / ".tls-history"
API = "sausage-test-sausage-api-1"
BOT = "sausage-test-sausage-maxbot-1"
OPS = "sausage-test-operations-1"
PEM = serialization.Encoding.PEM


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def cmd(*args, timeout=30):
    return subprocess.run(
        args,
        check=True,
        capture_output=True,
        text=True,
        timeout=timeout,
    ).stdout.strip()


def issue(now):
    key = rsa.generate_private_key(public_exponent=65537, key_size=3072)
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "localhost")])
    cert = (
        x509.CertificateBuilder()
        .subject_name(name)
        .issuer_name(name)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - timedelta(minutes=5))
        .not_valid_after(now + timedelta(days=90))
        .add_extension(
            x509.SubjectAlternativeName(
                [
                    x509.DNSName("localhost"),
                    x509.IPAddress(ipaddress.ip_address("127.0.0.1")),
                ]
            ),
            critical=False,
        )
        .add_extension(
            x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), critical=False
        )
        .sign(key, hashes.SHA256())
    )
    return cert.public_bytes(PEM), key.private_bytes(
        PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()
    )


def validate(crt, key, trust):
    cert = x509.load_pem_x509_certificate(crt)
    require(
        crt.strip() == trust.strip(), "Caddy trust file differs from API certificate"
    )
    require(cert.subject == cert.issuer, "Expected self-signed localhost certificate")
    cert.verify_directly_issued_by(cert)
    private = serialization.load_pem_private_key(key, password=None)
    require(
        private.public_key().public_numbers() == cert.public_key().public_numbers(),
        "Certificate and key mismatch",
    )
    san = cert.extensions.get_extension_for_class(x509.SubjectAlternativeName).value
    require(
        x509.DNSName("localhost") in san
        and x509.IPAddress(ipaddress.ip_address("127.0.0.1")) in san,
        "Invalid SAN",
    )
    require(
        ExtendedKeyUsageOID.SERVER_AUTH
        in cert.extensions.get_extension_for_class(x509.ExtendedKeyUsage).value,
        "Invalid EKU",
    )
    return cert.not_valid_after_utc


def acl(path):
    return cmd("getfacl", "-cn", str(path))


def check_layout():
    for path in (CERT, KEY, TRUST, CONFIG):
        s = path.lstat()
        require(
            stat.S_ISREG(s.st_mode)
            and s.st_uid == 0
            and s.st_nlink == 1
            and not s.st_mode & 0o022
            and path.resolve() == path,
            f"Unsafe file {path}",
        )
    require(
        HOME.stat().st_uid == 0 and not HOME.stat().st_mode & 0o077,
        "Unsafe secret directory",
    )
    require(
        "tls_trust_pool file /etc/caddy/sausage-api.crt" in CONFIG.read_text(),
        "Unexpected Caddy trust path",
    )
    for path in (KEY, CERT):
        rules = acl(path).splitlines()
        for uid in [1654, 65534] if path == KEY else [1654, 65534, 70]:
            require(f"user:{uid}:r--" in rules, f"Missing ACL {uid} on {path.name}")
        require(
            "mask::r--" in rules and "other::---" in rules,
            "Unexpected secret permissions",
        )
    for container in (API, BOT, OPS):
        mounts = json.loads(
            cmd("docker", "inspect", "--format", "{{json .Mounts}}", container)
        )
        for path in [CERT] if container == OPS else [CERT, KEY]:
            require(
                any(
                    m["Source"] == str(path)
                    and m["Destination"] == "/run/secrets/" + path.name
                    and not m["RW"]
                    for m in mounts
                ),
                f"Check bind mounts for {container}",
            )
    cmd("caddy", "validate", "--config", str(CONFIG))


def endpoint(host, port):
    ctx = ssl.create_default_context(cafile=str(CERT) if port != 443 else None)
    client = http.client.HTTPSConnection(host, port, timeout=5, context=ctx)
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=5) as conn:
            client.sock = ctx.wrap_socket(conn, server_hostname=host)
        if port != 443:
            expected = ssl.PEM_cert_to_DER_cert(CERT.read_text())
            require(
                client.sock.getpeercert(binary_form=True) == expected,
                "Unexpected live certificate",
            )
        client.request(
            "GET", "/health/ready" if port == 8443 else "/api/v1/order-pools/current"
        )
        res = client.getresponse()
        if port == 8443:
            require(res.status == 200, "Bot unavailable")
            data = json.loads(res.read(16384))
            require(
                data.get("mode") == "polling"
                and all(
                    data.get(k) is True
                    for k in (
                        "backend",
                        "polling",
                        "pollingEnabled",
                        "outbox",
                        "outboxEnabled",
                    )
                ),
                "Bot not ready",
            )
        else:
            require(res.status == 401, f"Expected 401 on port {port}")
    finally:
        client.close()


def healthy(name):
    require(
        cmd("docker", "inspect", "--format", "{{.State.Health.Status}}", name)
        == "healthy",
        f"Not healthy: {name}",
    )


def wait_for(check, seconds=120):
    end = time.monotonic() + seconds
    while True:
        try:
            check()
            return
        except (
            RuntimeError,
            OSError,
            subprocess.SubprocessError,
            http.client.HTTPException,
        ):
            if time.monotonic() >= end:
                raise
            time.sleep(3)


def activate(domain):
    # Restart existing containers so Docker remounts the replaced files.
    # No compose recreation, no database restart and no changes to bot mode.
    for name in (API, BOT, OPS):
        cmd("docker", "restart", name, timeout=100)
        if name == API:
            wait_for(lambda: endpoint("localhost", 9443), 60)
            cmd("caddy", "reload", "--force", "--config", str(CONFIG))
            wait_for(lambda: endpoint(domain, 443), 30)
        if name == BOT:
            wait_for(lambda: endpoint("localhost", 8443))
        wait_for(lambda target=name: healthy(target))
    endpoint(domain, 443)


def sync_dir(folder):
    fd = os.open(folder, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def write_new(path, data):
    with path.open("xb") as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())


def replace(path, data):
    # Preserve the numeric user ACLs even on a newly allocated inode.
    fd, temp = tempfile.mkstemp(dir=path.parent, prefix=".shop-tls-")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            cmd("cp", "--attributes-only", "--preserve=mode,ownership", str(path), temp)
            require(
                acl(path) == acl(temp) and Path(temp).read_bytes() == data,
                "Staging failed",
            )
            os.fsync(f.fileno())
        os.replace(temp, path)
        sync_dir(path.parent)
    finally:
        Path(temp).unlink(missing_ok=True)


def install(data):
    validate(*data)
    for path, content in zip((CERT, KEY, TRUST), data, strict=True):
        replace(path, content)


def verify_staging():
    # Exercise the actual filesystem and ACL tools with throwaway data only.
    for path in (CERT, KEY, TRUST):
        with tempfile.TemporaryDirectory(
            dir=path.parent, prefix=".shop-preview-"
        ) as tmp:
            sample = Path(tmp) / "sample"
            write_new(sample, b"test")
            cmd(
                "cp",
                "--attributes-only",
                "--preserve=mode,ownership",
                str(path),
                str(sample),
            )
            replace(sample, b"preview")
            require(
                acl(path) == acl(sample) and sample.read_bytes() == b"preview",
                "ACL preview failed",
            )


def restore(history, domain):
    marker = history / "pending"
    name = marker.read_text()
    require(re.fullmatch(r"previous-[a-zA-Z0-9_-]+", name), "Bad rollback marker")
    old = tuple((history / name / p.name).read_bytes() for p in (CERT, KEY, TRUST))
    install(old)
    activate(domain)
    marker.unlink()
    sync_dir(history)
    print("Rollback verified")


def rotate(history, domain, old, new):
    marker = history / "pending"
    folder = Path(tempfile.mkdtemp(dir=history, prefix="previous-"))
    for path, content in zip((CERT, KEY, TRUST), old, strict=True):
        write_new(folder / path.name, content)
    sync_dir(folder)
    write_new(marker, folder.name.encode())
    sync_dir(history)
    try:
        install(new)
        activate(domain)
    except Exception:
        print("Activation failed. Restoring previous files.", file=sys.stderr)
        restore(history, domain)
        raise
    marker.unlink()
    sync_dir(history)
    print("Renewal verified. Previous files:", folder)


def main():
    import fcntl

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    require(os.geteuid() == 0, "Run on the VPS as root")
    os.umask(0o077)
    domain = (
        Path("/etc/sausage-shop-check.conf")
        .read_text()
        .strip()
        .removeprefix("SHOP_DOMAIN=")
    )
    require(re.fullmatch(r"[a-zA-Z0-9.-]+", domain), "Invalid shop domain")
    with open("/run/sausage-shop-tls.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if HISTORY.exists() or HISTORY.is_symlink():
            require(
                HISTORY.resolve() == HISTORY
                and HISTORY.is_dir()
                and HISTORY.stat().st_uid == 0
                and not HISTORY.stat().st_mode & 0o077,
                "Unsafe history directory",
            )
        if (HISTORY / "pending").exists():
            require(
                args.apply, "Interrupted rotation. Review service logs before recovery."
            )
            restore(HISTORY, domain)
            return
        old = tuple(p.read_bytes() for p in (CERT, KEY, TRUST))
        expires = validate(*old)
        now = datetime.now(UTC)
        due = expires <= now + timedelta(days=30)
        print(f"Local TLS expires {expires.isoformat()}, due={due}", flush=True)
        if args.apply and not due:
            return
        check_layout()
        verify_staging()
        for name in (API, BOT, OPS):
            healthy(name)
        endpoint("localhost", 9443)
        endpoint("localhost", 8443)
        endpoint(domain, 443)
        print("OK ACL, Docker, API, MAX and Caddy")
        crt, key = issue(now)
        new = (crt, key, crt)
        require(
            validate(*new) > now + timedelta(days=89), "Candidate validity too short"
        )
        if not args.apply:
            print(
                "DRY RUN OK. Candidate validated in memory. No certificate changes or restarts."
            )
            return
        HISTORY.mkdir(mode=0o700, exist_ok=True)
        sync_dir(HOME)
        rotate(HISTORY, domain, old, new)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:  # noqa: BLE001 - avoid printing secrets from libraries
        print(
            "FAILED:",
            type(exc).__name__,
            str(exc) if isinstance(exc, RuntimeError) else "",
            file=sys.stderr,
        )
        if isinstance(exc, subprocess.CalledProcessError):
            print("Command failed:", exc.cmd[0], exc.cmd[1], file=sys.stderr)
        sys.exit(1)
