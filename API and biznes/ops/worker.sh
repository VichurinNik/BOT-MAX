#!/bin/sh
set -eu
set -o pipefail
umask 077
backup(){
  target="/backups/shop-$(date -u +%Y%m%dT%H%M%SZ).dump.age"
  PGPASSWORD="$(cat /run/secrets/backup)" pg_dump -h sausage-postgres -U shop_reader -d sausage -Fc --no-owner --no-acl |
     age -r "$(cat /run/secrets/recipient)" -o "$target.partial" || return 1
  mv "$target.partial" "$target" || return 1
  echo "Backup OK: $target"
}
case "$1" in
  backup) backup; exit ;;
  check) test -f /tmp/tick && test $(($(date +%s)-$(cat /tmp/tick))) -lt 180 && test ! -f /tmp/problem; exit ;;
  monitor) ;;
  *) exec "$@" ;;
esac
last=0
last_errors=0
while true; do
  now=$(date +%s)
  problem=""
  if [ $((now-last)) -ge 86400 ]; then
    if backup; then last=$now; else problem="backup"; fi
  fi
  curl -fsS --max-time 5 http://sausage-api:8080/health/ready >/dev/null || problem="$problem readiness"
  curl -fsS --max-time 6 --cacert /run/secrets/tls.crt --connect-to localhost:8443:sausage-maxbot:8443 https://localhost:8443/health/ready >/dev/null || problem="$problem maxbot"
  if status=$(curl -fsS --max-time 5 http://sausage-api:8080/health/operations); then
    set -- $status
    [ "$1" -le "$last_errors" ] || problem="$problem http500"
    [ "$2" -eq 0 ] || problem="$problem pending_notifications=$2"
    last_errors=$1
  else problem="$problem metrics"; fi
  if [ -n "$problem" ]; then
    echo "$(date -u) $problem" | tee -a /alerts/events.log >&2
    touch /tmp/problem
  else
    rm -f /tmp/problem
  fi
  echo "$now" >/tmp/tick
  sleep 60
done
