#!/usr/bin/env bash
set -Eeuo pipefail

[[ $EUID == 0 ]] || { echo 'Запустите установку от root.' >&2; exit 1; }
source_dir=$(cd -- "$(dirname -- "$0")" && pwd -P)
state=/opt/sausage-shop/api-cd
service=bot-max-api-cd.service
timer=bot-max-api-cd.timer
[[ -s $state/update.py && -s $state/deployed-sha ]]
[[ -f '/opt/shop-fresh-1.0/API and biznes/compose.private.yaml' ]]
[[ -f /opt/shop-fresh-1.0/compose.network.yaml ]]
[[ -s /opt/sausage-secrets/max-token && -s /opt/sausage-secrets/max-ca.pem ]]
systemctl cat "$service" "$timer" >/dev/null

python3 -c 'import pathlib,sys; p=pathlib.Path(sys.argv[1]); compile(p.read_bytes(), str(p), "exec")' "$source_dir/update.py"

(
  flock -w 20 9 || { echo 'CD выполняется. Повторите после окончания запуска.' >&2; exit 1; }
  backup=$(mktemp "$state/update.py.previous.XXXXXX")
  install -m 750 "$state/update.py" "$backup"
  install -m 750 "$source_dir/update.py" "$state/update.py.new"
  mv -fT -- "$state/update.py.new" "$state/update.py"

  dropin="/etc/systemd/system/$service.d"
  install -d -m 755 "$dropin"
  printf '[Service]\nTimeoutStartSec=50min\n' > "$dropin/timeout.conf"
) 9>"$state/deploy.lock"

systemctl daemon-reload
systemctl enable --now "$timer"
systemctl start --no-block "$service"
echo 'CD для API и MAX установлен. Журнал: journalctl -u bot-max-api-cd.service -n 40 --no-pager'
