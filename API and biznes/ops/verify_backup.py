"""Restore a trusted shop archive on a disposable, offline PostgreSQL 18 instance."""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess

# The same aggregate query runs against the original fixture in check.py.
# Numeric order statuses match Domain/Rules.cs (4 delivered, 6 pending, 7 rejected).
SUMMARY = """
SELECT json_build_object(
    'orders', count(*), 'latest', max("Id"),
    'pending', count(*) FILTER (WHERE "Status" = 6),
    'rejected', count(*) FILTER (WHERE "Status" = 7),
    'delivered', count(*) FILTER (WHERE "Status" = 4),
    'deliveredGoods', coalesce(sum("FinalTotal") FILTER (WHERE "Status" = 4), 0),
    'deliveredFees', coalesce(sum("DeliveryFee") FILTER (WHERE "Status" = 4), 0),
    'lines', (SELECT count(*) FROM "Line"),
    'customers', (SELECT count(*) FROM "Customer"),
    'products', (SELECT count(*) FROM "Product"),
    'recipes', (SELECT count(*) FROM "Recipe"),
    'pools', (SELECT count(*) FROM "Pool"),
    'needs', (SELECT count(*) FROM "Need"),
    'owners', (SELECT count(*) FROM "AspNetUsers"),
    'migrations', (SELECT count(*) FROM "__EFMigrationsHistory")
) FROM "Order";
"""

# No host paths, passwords or key text in command arguments. The first N bytes
# of stdin are the identity file. Only the encrypted dump follows that prefix.
RESTORE = """
set -eu
set -o pipefail
umask 077
export PGDATA=/tmp/pg PGHOST=/tmp
dd bs=1 count="$1" of=/tmp/identity 2>/dev/null
initdb --no-sync --auth-local=trust --auth-host=reject --encoding=UTF8 --locale=C >/dev/null 2>&1
pg_ctl -D "$PGDATA" -o "-h '' -k /tmp -c shared_buffers=16MB" -l /tmp/pg.log -w start >/dev/null
trap 'pg_ctl -D "$PGDATA" -m fast -w stop >/dev/null' EXIT
createuser --no-superuser --no-createdb --no-createrole restore_reader
createdb -O restore_reader rehearsal
age -d -i /tmp/identity 2>/tmp/age.log |
    pg_restore -U restore_reader -d rehearsal --no-owner --no-acl \
        --exit-on-error --single-transaction 2>/tmp/restore.log
psql -XAt -U restore_reader -d rehearsal -v ON_ERROR_STOP=1 <<'SQL'
""" + SUMMARY + "\nSQL\n"


def verify(archive: Path, key: Path) -> dict:
    if not archive.is_file() or not key.is_file() or not 0 < key.stat().st_size <= 8192:
        raise ValueError("Check archive and identity file")
    endpoint = subprocess.check_output(
        ["docker", "context", "inspect", "--format", "{{.Endpoints.docker.Host}}"], text=True
    ).strip()
    if os.getenv("DOCKER_HOST") or not endpoint.startswith(("unix:///", "npipe:////./pipe/")):
        raise ValueError("Use a local Docker context without DOCKER_HOST")
    command = [
        "docker", "run", "--rm", "-i", "--network", "none", "--pull", "never",
        "--read-only", "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
        "--log-driver", "none", "--tmpfs", "/tmp:rw,noexec,nosuid,nodev,size=512m",
        "--pids-limit", "64", "--memory", "768m", "--user", "postgres",
        "--entrypoint", "sh", "shop-ops-local", "-ec", RESTORE, "verify", str(key.stat().st_size),
    ]
    with archive.open('rb') as source, key.open('rb') as identity:
        with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as process:
            try:
                shutil.copyfileobj(identity, process.stdin)
                shutil.copyfileobj(source, process.stdin)
                process.stdin.close()
            except BrokenPipeError:
                raise RuntimeError("Backup verification failed") from None
            output = process.stdout.read()
            if process.wait():
                raise RuntimeError("Backup verification failed")
    return json.loads(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("identity", type=Path)
    args = parser.parse_args()
    try:
        print(json.dumps(verify(args.archive, args.identity), indent=2))
    except (ValueError, RuntimeError, OSError, subprocess.SubprocessError) as error:
        raise SystemExit(f"Restore failed ({type(error).__name__}). Check local Docker, image, key, archive and memory.") from None
