#!/bin/bash
# Build a separate image and query MAX without starting the order worker.
set -euo pipefail
cd "$(dirname "$0")"
base=sausage-test-sausage-maxbot-1
home=/opt/sausage-secrets
image=shop-max-network:1.0
test -s "$home/max-token" && test -s "$home/max-ca.pem" || { echo "Missing MAX credentials or CA"; exit 1; }
source_id=$(docker inspect --type container --format '{{.Image}}' "$base")
docker tag "$source_id" shop-max-base:before-network
docker build --pull=false --network none -t "$image" .
# Only the public CA is mounted. Token goes via stdin, never argv or environment.
setfacl -m u:65534:r "$home/max-ca.pem"
docker run --rm -i --pull never --read-only --cap-drop ALL --security-opt no-new-privileges \
  --mount "type=bind,src=$home/max-ca.pem,dst=/max-ca.pem,readonly" \
  -e MAX_CA_FILE=/max-ca.pem -e MAX_TLS12_ONLY=true -e MAX_IPV4_FAILOVER=true \
  --entrypoint python "$image" -m sausage_bot.probe < "$home/max-token"
