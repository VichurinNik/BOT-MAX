#!/bin/bash
# Fresh VPS only. Never remove existing databases or rerun initialization over secrets.
set -Eeuo pipefail
trap 'echo "STOP: line $LINENO. Fix the error and repeat the same stage." >&2' ERR
cd "$(dirname "$0")"
root=$(pwd -P)
export SHOP_HOME=/opt/sausage-secrets BUSINESS_ZONE=Europe/Samara
export COMPOSE_DISABLE_ENV_FILE=1 COMPOSE_PARALLEL_LIMIT=1 BACKUP_INTERVAL_SECONDS=3600
export DEBIAN_FRONTEND=noninteractive
domain=sosiska2603.duckdns.org
state=/var/lib/sausage-bootstrap-v1
home=$SHOP_HOME
die(){ echo "$*" >&2; exit 1; }
[[ $EUID == 0 && $root == /opt/shop-fresh-1.0 ]] || die "Run as root from /opt/shop-fresh-1.0"
source /etc/os-release
[[ $ID == ubuntu && $VERSION_ID == 26.04 && $(uname -m) == x86_64 ]] || die "Requires Ubuntu 26.04 amd64"
[[ -z ${DOCKER_HOST:-} && -z ${DOCKER_CONTEXT:-} ]] || die "Local Docker required"
exec 9>/run/shop-install.lock
flock -n 9 || die "Already running"
cd "$root/API and biznes"
dc(){ docker compose -p sausage-test -f compose.secure.yaml "$@"; }
live(){ dc -f compose.private.yaml -f "$root/compose.network.yaml" "$@"; }

if [[ ${1:-} == max ]]; then
  [[ -f $state/ready ]] || die "Complete base installation first"
  [[ ! -f $state/live ]] || die "Already enabled"
  if [[ ! -s $home/max-token ]]; then
    set +x
    read -rsp "New MAX token (hidden): " token </dev/tty
    echo
    [[ -n $token && $token != *[[:space:]]* ]] || die "Invalid token"
    printf '%s' "$token" >"$home/max-token"
    unset token
  fi
  result=$(docker run --rm -i --pull never --read-only --cap-drop ALL --security-opt no-new-privileges \
    --mount "type=bind,src=$home/max-ca.pem,dst=/max-ca.pem,readonly" \
    -e MAX_CA_FILE=/max-ca.pem -e MAX_TLS12_ONLY=true -e MAX_IPV4_FAILOVER=true \
    --entrypoint python shop-max-network:1.0 -m sausage_bot.probe < "$home/max-token")
  printf '%s\n' "$result"
  [[ $result == $'MAX ID: 675478520\nWebhooks: 0' ]] || die "Check bot ID and Webhooks"
  live config --quiet
  live up -d --no-deps --no-build --wait --wait-timeout 180 sausage-maxbot
  systemctl enable --now shop-check.timer
  systemctl start shop-check.service
  touch "$state/live"
  echo "MAX polling enabled"
  exit 0
fi

[[ ${1:-} == base ]] || die "Use base or max"
[[ ! -f $state/ready ]] || die "Base already installed"
if [[ ! -f $state/new ]]; then
  for p in "$home" /opt/sausage-shop /etc/caddy/Caddyfile /var/lib/docker /etc/sausage-shop-check.conf; do
    [[ ! -e $p && ! -L $p ]] || die "Existing installation: $p"
  done
  [[ ${SSH_CONNECTION##* } == 22 ]] || die "Use SSH on port 22"
  install -d -m 700 "$state"
  touch "$state/new"
fi
if [[ ! -f $state/packages ]]; then
  apt-get update
  apt-get install -y ca-certificates curl gnupg acl python3-cryptography openssl ufw fail2ban python3-systemd unattended-upgrades nano
  install -d -m 755 /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable" >/etc/apt/sources.list.d/shop-docker.list
  curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/gpg.key | gpg --batch --yes --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt -o /etc/apt/sources.list.d/caddy-stable.list
  chmod 644 /etc/apt/keyrings/docker.asc /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  apt-get update
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin caddy
  systemctl enable --now docker caddy
  printf '[sshd]\nenabled = true\nbackend = systemd\n' >/etc/fail2ban/jail.d/shop.local
  fail2ban-client -t
  systemctl enable --now fail2ban
  systemctl restart fail2ban
  systemctl enable --now apt-daily.timer apt-daily-upgrade.timer
  printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' >/etc/apt/apt.conf.d/20auto-upgrades
  [[ ${SSH_CONNECTION##* } == 22 ]] || die "Check SSH port"
  ufw allow 22/tcp
  ufw default deny incoming
  ufw default allow outgoing
  ufw --force enable
  if [[ $(wc -l </proc/swaps) == 1 && ! -e /shop.swap ]]; then
    install -m 600 /dev/null /shop.swap
    dd if=/dev/zero of=/shop.swap bs=1M count=2048 status=none
    mkswap /shop.swap
    swapon /shop.swap
    echo '/shop.swap none swap sw 0 0' >>/etc/fstab
  fi
  touch "$state/packages"
fi
if [[ ! -f $state/built ]]; then
  dc config --quiet
  for service in operations sausage-migrate sausage-api sausage-maxbot; do dc build "$service"; done
  docker tag sausage-test-sausage-maxbot:latest shop-max-network:1.0
  docker pull postgres:18-alpine
  [[ $(docker run --rm --network none postgres:18-alpine id -u postgres) == 70 ]] || die "Verify postgres UID"
  [[ $(docker run --rm --network none --entrypoint id sausage-test-sausage-api -u) == 1654 ]] || die "Verify API UID"
  [[ $(docker run --rm --network none --entrypoint id shop-max-network:1.0 -u) == 65534 ]] || die "Verify bot UID"
  touch "$state/built"
fi
if [[ ! -d $home ]]; then python3 -I -B ops/prepare.py; fi
for file in owner totp postgres runtime backup tls.key tls.crt protection.pfx restore.agekey; do
  [[ -s $home/$file ]] || die "Missing $file. Do not erase secrets."
done
install -m 600 "$root/max-ca.pem" "$home/max-ca.pem"
(
 cd "$home"
 setfacl -m u:1654:r postgres runtime backup owner bot totp protection.pfx protection-pass tls.crt tls.key
 setfacl -m u:65534:r webhook bot callback max-token tls.crt tls.key max-ca.pem
 setfacl -m u:70:r postgres backup recipient tls.crt
 setfacl -m u:70:rwx backups alerts
)
dc up -d --no-build --wait --wait-timeout 240 sausage-maxbot
dc up -d --no-deps --no-build --wait --wait-timeout 180 operations
install -m 644 "$home/tls.crt" /etc/caddy/sausage-api.crt
cat > "$state/Caddyfile" <<EOF
$domain {
    handle /api/v1/* {
        reverse_proxy https://127.0.0.1:9443 {
            transport http {
                tls_trust_pool file /etc/caddy/sausage-api.crt
            }
        }
    }
    respond 404
}
EOF
caddy validate --config "$state/Caddyfile" --adapter caddyfile
install -m 644 "$state/Caddyfile" /etc/caddy/Caddyfile
ufw allow 80/tcp
ufw allow 443/tcp
systemctl reload caddy
printf 'SHOP_DOMAIN=%s\n' "$domain" >/etc/sausage-shop-check.conf
install -d /opt/sausage-shop/{shop-maintenance-1.0,shop-tls-1.0}
install -m 644 ops/maintenance/check.py /opt/sausage-shop/shop-maintenance-1.0/
install -m 644 ops/renewal/renew.py /opt/sausage-shop/shop-tls-1.0/
install -m 644 ops/{maintenance/shop-check,renewal/shop-tls-renew}.{service,timer} /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now shop-tls-renew.timer
dc ps
ls -lh "$home/backups"
echo "Waiting for HTTPS. Check DuckDNS if this fails."
for attempt in {1..30}; do
  code=$(curl --noproxy '*' --resolve "$domain:443:127.0.0.1" -s --max-time 5 -o /dev/null -w '%{http_code}' "https://$domain/api/v1/order-pools/current" || true)
  if [[ $code == 401 ]]; then
    touch "$state/ready"
    echo "BASE OK. HTTPS 401. MAX still in mock mode."
    exit 0
  fi
  sleep 4
done
die "Check DNS and journalctl -u caddy. Repeat base after fixing."
