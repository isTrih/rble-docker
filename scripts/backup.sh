#!/usr/bin/env bash
# Work from the project directory so the selected Compose volume is unambiguous.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p backups
name="backups/rble-$(date -u +%Y%m%dT%H%M%SZ).tgz"
temporary=$(mktemp backups/.partial.XXXXXXXX)
resume=no
finish_backup() {
  rm -f "$temporary"
  if [[ "$resume" == yes ]]; then docker compose up -d --wait server; fi
}
trap finish_backup EXIT
if [[ -n "$(docker compose ps --status running -q server)" ]]; then
  docker compose stop server
  resume=yes
fi
docker compose run --rm -T --no-deps --entrypoint sh server -ec \
  'cd /data && test -s rble.sqlite && test -s rble.ini && tar -czf - .' > "$temporary"
tar -tzf "$temporary" >/dev/null
ln "$temporary" "$name"
echo "Backup: $name"
