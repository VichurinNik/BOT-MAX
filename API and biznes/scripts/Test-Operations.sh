#!/bin/sh
# Exercise the real worker and age without any host secret, database or network.
set -eu
docker run --rm -i --pull never --network none --read-only --cap-drop ALL \
    --security-opt no-new-privileges --tmpfs /tmp:rw,exec,nodev,nosuid --tmpfs /run/secrets \
    --tmpfs /alerts --tmpfs /backups "${OPS_IMAGE:-shop-ops-local}" sh -s <<'TEST'
set -eu
fail() { echo "FAIL: $*" >&2; exit 1; }
worker() { sh /opt/worker.sh "$@"; }
mkdir /tmp/bin
export PATH="/tmp/bin:$PATH"
echo fixture-only >/run/secrets/backup
age-keygen -o /tmp/key 2>/dev/null
age-keygen -y /tmp/key >/run/secrets/recipient
cat > /tmp/bin/pg_dump <<'DUMP'
#!/bin/sh
printf 'PGDMP synthetic order'
exit "${EXIT_DUMP:-0}"
DUMP
cat > /tmp/bin/psql <<'PSQL'
#!/bin/sh
echo "${CLOSED:-0}"
PSQL
cat > /tmp/bin/df <<'DF'
#!/bin/sh
echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'
echo "disk 10000000 2000000 ${AVAILABLE:-8000000} 20% /backups"
DF
cat > /tmp/bin/curl <<'CURL'
#!/bin/sh
case "$*" in
  */health/operations*) echo "${METRICS:-0 0}" ;;
  *) exit "${EXIT_HTTP:-0}" ;;
esac
CURL
cat > /tmp/bin/date <<'CLOCK'
#!/bin/sh
case "$*" in
  +%s) echo "${NOW:-1800000000}" ;;
  *) echo 20270115T080000Z ;;
esac
CLOCK
chmod +x /tmp/bin/*
[ "$(command -v pg_dump)" = /tmp/bin/pg_dump ] || fail 'test dump not in PATH'
export EXIT_DUMP=1
if worker backup; then fail 'failed pg_dump reported as successful'; fi
[ -z "$(ls -A /backups)" ] || fail 'part of a failed dump left on disk'
unset EXIT_DUMP
worker backup
worker backup
set -- /backups/*.dump.age
[ "$#" = 2 ] || fail 'two simultaneous backups overwrote each other'
for archive do
    [ "$(age -d -i /tmp/key "$archive")" = 'PGDMP synthetic order' ] || fail 'restore failed'
    [ "$(stat -c %a "$archive")" = 600 ] || fail 'archive not private'
done
echo 'Partial write, collision, file permissions and decryption OK'
export BACKUP_INTERVAL_SECONDS=0
if worker cycle; then fail 'accepted invalid interval'; fi
export BACKUP_INTERVAL_SECONDS=3600
openssl req -x509 -newkey rsa:2048 -nodes -days 90 -subj /CN=localhost \
    -keyout /tmp/fixture.key -out /run/secrets/tls.crt 2>/dev/null
worker cycle
worker check
count=$(ls -1 /backups | wc -l)
export NOW=1800003599
if worker check; then fail 'stale heartbeat'; fi
worker cycle
[ "$(ls -1 /backups | wc -l)" = "$count" ] || fail 'unexpected early backup'
export NOW=1800003600 EXIT_DUMP=1
if worker cycle || worker check; then fail 'failed backup not detected'; fi
unset EXIT_DUMP
worker cycle
worker check
[ "$(ls -1 /backups | wc -l)" = "$((count+1))" ] || fail 'failed backup not retried'
echo 'Backup interval, stale heartbeat and retry OK'
export CLOSED=1
worker cycle
worker cycle
[ "$(ls -1 /backups | wc -l)" = "$((count+2))" ] || fail 'one extra backup per closed pool expected'
export CLOSED=bad
if worker cycle || worker check; then fail 'broken pool query hidden'; fi
export CLOSED=1
worker cycle
for f in /backups/shop-*.dump.age; do mv "$f" /tmp/; done
if worker check; then fail 'missing backup hidden'; fi
worker cycle
worker check
[ "$(ls -1 /backups | wc -l)" = 1 ] || fail 'missing backup not replaced'
export AVAILABLE=100000
worker cycle
grep -q 'low_disk' /alerts/events.log || fail 'no low disk warning'
unset AVAILABLE
echo 'Pool close, missing archive and low disk alerts OK'
for METRICS in '0 1' 'foo' '0' '0 0 0' '1 0'; do
    export METRICS
    if worker cycle || worker check; then fail "unexpected success for $METRICS"; fi
done
worker cycle
worker check
export EXIT_HTTP=1
if worker cycle || worker check; then fail 'HTTP outage hidden'; fi
before=$(wc -l </alerts/events.log)
if worker cycle; then fail 'repeated HTTP outage hidden'; fi
[ "$before" = "$(wc -l </alerts/events.log)" ] || fail 'duplicate alert'
unset EXIT_HTTP
worker cycle
worker check
grep -q 'recovered' /alerts/events.log || fail 'no recovery notice'
openssl req -x509 -newkey rsa:2048 -nodes -days 6 -subj /CN=localhost \
    -keyout /tmp/fixture.key -out /run/secrets/tls.crt 2>/dev/null
worker cycle
grep -q 'tls_expires_7d' /alerts/events.log || fail 'no certificate warning'
echo 'Metrics, API and bot outages, recovery and TLS warning OK'
TEST
