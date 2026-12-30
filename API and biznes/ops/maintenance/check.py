"""Read-only checks for the sausage-test installation. Python 3.10+."""

import argparse
import http.client
import json
import re
import shutil
import socket
import ssl
import subprocess
import sys
import time
from datetime import UTC, datetime
from pathlib import Path

HOME = Path("/opt/sausage-secrets")
FILES = re.compile(r"shop-\d{8}T\d{6}Z(?:-[a-zA-Z0-9]{6,12})?\.dump\.age")
DAY = 86400


def inventory(folder, now):
    times = []
    bad = 0
    for p in folder.iterdir():
        if not FILES.fullmatch(p.name) or p.is_symlink() or not p.is_file():
            continue
        st = p.stat()
        with p.open("rb") as f:
            if (
                st.st_size < 128
                or f.readline(32) != b"age-encryption.org/v1\n"
                or st.st_mtime > now + 60
            ):
                bad += 1
                continue
        times.append(st.st_mtime)
    return sorted(times, reverse=True), bad


def retention(times, now):
    kept = set()
    for stamp in times:
        date = datetime.fromtimestamp(stamp, UTC)
        age = now - stamp
        if age <= 2 * DAY:
            kept.add(stamp)
        elif age <= 30 * DAY:
            kept.add(date.date())
        elif age <= 183 * DAY:
            kept.add((date.year, date.month))
    return len(kept)


def containers():
    names = [
        "sausage-test-" + n + "-1"
        for n in ("sausage-postgres", "sausage-api", "sausage-maxbot", "operations")
    ]
    result = subprocess.run(
        [
            "docker",
            "inspect",
            "--type",
            "container",
            "--format",
            "{{.Name}} {{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}unknown{{end}}",
            *names,
        ],
        capture_output=True,
        text=True,
        timeout=15,
        check=True,
    )
    rows = result.stdout.splitlines()
    for row in rows:
        print(row)
    return set(rows) == {"/" + name + " running healthy" for name in names}


def endpoint(host, port, path, ca=None):
    context = ssl.create_default_context(cafile=str(ca) if ca else None)
    client = http.client.HTTPSConnection(host, port, timeout=6, context=context)
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=6) as conn:
            client.sock = context.wrap_socket(conn, server_hostname=host)
        expires = ssl.cert_time_to_seconds(client.sock.getpeercert()["notAfter"])
        client.request("GET", path, headers={"Accept": "application/json"})
        response = client.getresponse()
        days = (expires - time.time()) / DAY
        print(f"TLS {port}: {days:.1f} days, HTTP {response.status}")
        if port == 8443:
            if response.status != 200:
                return False
            state = json.loads(response.read(16384))
            return (
                days > 30
                and isinstance(state, dict)
                and state.get("mode") == "polling"
                and all(
                    state.get(key) is True
                    for key in (
                        "backend",
                        "polling",
                        "pollingEnabled",
                        "outbox",
                        "outboxEnabled",
                    )
                )
            )
        return days > 30 and response.status == 401
    finally:
        client.close()


def backups():
    now = time.time()
    times, bad = inventory(HOME / "backups", now)
    free = shutil.disk_usage(HOME / "backups").free / 1024**3
    age = (now - times[0]) / 60 if times else float("inf")
    print(
        f"Backups: {len(times)}, latest {age:.1f} min ago, invalid {bad}, free {free:.2f} GiB"
    )
    print(f"Retention preview: keep {retention(times, now)} of {len(times)}, deleted 0")
    return age <= 70 and not bad and free >= 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("domain")
    host = parser.parse_args().domain
    if not re.fullmatch(r"[a-zA-Z0-9.-]{1,253}", host):
        parser.error("Use a domain without protocol or port")
    cert = HOME / "tls.crt"
    checks = {
        "Docker": containers,
        "Backups": backups,
        "Internal API": lambda: endpoint(
            "localhost", 9443, "/api/v1/order-pools/current", cert
        ),
        "MAX worker": lambda: endpoint("localhost", 8443, "/health/ready", cert),
        "Caddy": lambda: endpoint(host, 443, "/api/v1/order-pools/current"),
    }
    failed = []
    for label, check in checks.items():
        try:
            if check():
                print("OK", label)
                continue
        except (
            OSError,
            ValueError,
            subprocess.SubprocessError,
            http.client.HTTPException,
        ) as exc:
            print(label, type(exc).__name__)
        failed.append(label)
        print("CHECK", label)
    return int(bool(failed))


if __name__ == "__main__":
    sys.exit(main())
