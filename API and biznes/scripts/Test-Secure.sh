#!/bin/bash
# Disposable Linux lab only. Uses local Docker and a fresh project with synthetic data.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
[[ -z "${DOCKER_HOST:-}" && "$(docker context inspect --format '{{.Endpoints.docker.Host}}')" == unix:///* ]] ||
    { echo "Use a local Docker Engine" >&2; exit 1; }
for cmd in python3 openssl setfacl; do command -v "$cmd" >/dev/null; done
python3 -c 'import cryptography'

project="shopguard$(openssl rand -hex 16)"
base=$(mktemp -d /tmp/shopcheck.XXXXXXXX)
export COMPOSE_PROJECT_NAME="$project" COMPOSE_FILE=compose.secure.yaml COMPOSE_DISABLE_ENV_FILE=1
export SHOP_HOME="$base/$project" SHOP_PORT=19443 WEBHOOK_PORT=18443
export MAX_GROUP_ID=-100 BOT_MODE=mock MOCK_CAPTURE=true OUTBOX_ENABLED=true
export OUTBOX_POLL_INTERVAL=0.5 BUSINESS_ZONE=Europe/Samara BACKUP_INTERVAL_SECONDS=3600
started=0
cleanup() {
    [[ "$project" =~ ^shopguard[0-9a-f]{32}$ && "$base" == /tmp/shopcheck.???????? &&
        -d "$base" && ! -L "$base" && "$SHOP_HOME" == "$base/$project" ]] || return 1
    if (( started )); then
        docker compose -p "$project" -f compose.secure.yaml down --volumes || return 1
    fi
    rm -rf -- "$base"
}
trap cleanup EXIT
docker compose build operations sausage-migrate sausage-api sausage-maxbot
python3 ops/prepare.py
uid_of() {
    local uid
    uid=$(docker run --network none --pull never --rm --entrypoint id "$1" -u)
    [[ "$uid" =~ ^[1-9][0-9]*$ ]] || return 1
    printf '%s' "$uid"
}
app=$(uid_of "$project-sausage-api")
bot=$(uid_of "$project-sausage-maxbot")
ops=$(uid_of shop-ops-local)
pg=$(docker run --network none --pull never --rm postgres:18-alpine id -u postgres)
[[ "$pg" =~ ^[1-9][0-9]*$ ]]
(
    cd "$SHOP_HOME"
    setfacl -m "u:$app:r" postgres runtime backup owner bot totp protection.pfx protection-pass tls.crt tls.key
    setfacl -m "u:$bot:r" webhook bot callback max-token tls.crt tls.key
    setfacl -m "u:$pg:r" postgres
    setfacl -m "u:$ops:r" backup recipient tls.crt
    setfacl -m "u:$ops:rwx" backups alerts
)
started=1
docker compose up -d --no-build --wait --wait-timeout 180 sausage-maxbot
docker compose up -d --no-build --no-deps --wait --wait-timeout 120 operations
python3 -u ops/check.py
