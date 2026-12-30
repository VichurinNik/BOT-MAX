#!/bin/sh
# BusyBox ash in postgres:18-alpine. A failed pg_dump must fail the whole pipeline.
set -eu
set -o pipefail
umask 077

backup() (
    password=$(cat /run/secrets/backup) || exit 1
    recipient=$(cat /run/secrets/recipient) || exit 1
    [ -n "$password" ] && [ -n "$recipient" ] || exit 1
    stamp=$(date -u +%Y%m%dT%H%M%SZ) || exit 1
    partial=$(mktemp /backups/.partial.XXXXXX) || exit 1
    trap 'rm -f "$partial"' EXIT
    trap 'exit 1' INT TERM HUP
    target="/backups/shop-$stamp-${partial##*.}.dump.age"
    PGCONNECT_TIMEOUT=8 PGPASSWORD="$password" timeout -k 10 120 pg_dump \
        -h sausage-postgres -U shop_reader -d sausage -Fc --no-owner --no-acl \
        --no-password --lock-wait-timeout=30s |
        age -r "$recipient" >"$partial" || exit 1
    [ -s "$partial" ] || exit 1
    mv -n "$partial" "$target" || exit 1
    [ ! -e "$partial" ] || exit 1
    printf '%s\n' "$target"
)

has_copy() {
    [ -s /tmp/latest ] && [ -s "$(cat /tmp/latest)" ]
}

closed_pools() {
    password=$(cat /run/secrets/backup) || return 1
    PGCONNECT_TIMEOUT=8 PGPASSWORD="$password" PGOPTIONS="-c statement_timeout=5000" \
        timeout -k 2 15 psql -XAt --no-password -h sausage-postgres -U shop_reader -d sausage \
        -v ON_ERROR_STOP=1 -c 'SELECT count(*) FROM public."Pool" WHERE "ClosedAt" IS NOT NULL'
}

check() {
    [ ! -f /tmp/problem ] && [ -s /tmp/tick ] && [ -s /tmp/last-backup ] && has_copy || return 1
    now=$(date +%s)
    age_tick=$((now-$(cat /tmp/tick)))
    age_backup=$((now-$(cat /tmp/last-backup)))
    [ "$age_tick" -ge 0 ] && [ "$age_tick" -lt 180 ] &&
        [ "$age_backup" -ge 0 ] && [ "$age_backup" -lt $((interval+180)) ]
}

metrics() {
    status=$(curl -fsS --max-time 5 http://sausage-api:8080/health/operations) || return 1
    errors=${status%% *}
    pending=${status#* }
    case "$errors" in ''|*[!0-9]*) return 1 ;; esac
    case "$pending" in ''|*[!0-9]*) return 1 ;; esac
    [ "$errors $pending" = "$status" ] || return 1
    previous=0
    if [ -s /tmp/errors ]; then previous=$(cat /tmp/errors); fi
    if [ "$errors" -gt "$previous" ]; then problem="$problem http500"; fi
    if [ "$pending" -gt 0 ]; then problem="$problem pending_notifications=$pending"; fi
    echo "$errors" >/tmp/errors
}

cycle() {
    now=$(date +%s)
    problem=""
    warning=""
    last=0
    if [ -s /tmp/last-backup ]; then last=$(cat /tmp/last-backup); fi
    # Query before the dump. A concurrent closure is picked up on the next pass.
    saved=$(cat /tmp/closed 2>/dev/null || true)
    closed=$(closed_pools) || closed=""
    case "$closed" in ''|*[!0-9]*) problem=" pool_check"; closed="$saved" ;; esac
    if [ "$last" -eq 0 ] || [ "$now" -lt "$last" ] || [ $((now-last)) -ge "$interval" ] ||
        [ "$saved" != "$closed" ] || ! has_copy; then
        if target=$(backup); then
            echo "$target" >/tmp/latest
            echo "$closed" >/tmp/closed
            date +%s >/tmp/last-backup
            echo "Backup OK: $target"
        else
            problem="$problem backup"
        fi
    fi
    curl -fsS --max-time 5 http://sausage-api:8080/health/ready >/dev/null || problem="$problem readiness"
    curl -fsS --max-time 6 --cacert /run/secrets/tls.crt \
        --connect-to localhost:8443:sausage-maxbot:8443 https://localhost:8443/health/ready \
        >/dev/null || problem="$problem maxbot"
    metrics || problem="$problem metrics"
    if ! openssl x509 -in /run/secrets/tls.crt -noout -checkend 0 >/dev/null; then
        problem="$problem tls_invalid"
    elif ! openssl x509 -in /run/secrets/tls.crt -noout -checkend 604800 >/dev/null; then
        warning=" tls_expires_7d"
    elif ! openssl x509 -in /run/secrets/tls.crt -noout -checkend 2592000 >/dev/null; then
        warning=" tls_expires_30d"
    fi
    free=$(df -Pk /backups | awk 'NR == 2 {print $4}') || free=""
    case "$free" in
        ''|*[!0-9]*) problem="$problem disk_check" ;;
        *) if [ "$free" -lt 1048576 ]; then warning="$warning low_disk"; fi ;;
    esac
    event="$problem$warning"
    if [ "$event" != "$(cat /tmp/previous-event 2>/dev/null || true)" ]; then
        echo "$(date -u) ${event:-recovered}" | tee -a /alerts/events.log >&2
        echo "$event" >/tmp/previous-event
    fi
    if [ -n "$problem" ]; then
        echo "$problem" >/tmp/problem
    else
        rm -f /tmp/problem
    fi
    date +%s >/tmp/tick
}

case "$1" in
    backup) target=$(backup); echo "Backup OK: $target"; exit ;;
    check|monitor|cycle) ;;
    *) exec "$@" ;;
esac
interval=${BACKUP_INTERVAL_SECONDS:-3600}
case "$interval" in
    0*|*[!0-9]*|??????*) echo 'Invalid BACKUP_INTERVAL_SECONDS' >&2; exit 2 ;;
esac
if [ "$interval" -lt 60 ] || [ "$interval" -gt 86400 ]; then
    echo 'BACKUP_INTERVAL_SECONDS must be 60..86400' >&2
    exit 2
fi
case "$1" in
    check) check ;;
    cycle) cycle; check ;;
    monitor)
        while true; do
            cycle
            sleep 60
        done ;;
esac
