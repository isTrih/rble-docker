#!/usr/bin/env bash
# Run against prebuilt local images only. Private fixtures, no published ports.
set +x
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
export RBLE_MANAGED_IMAGE=${RBLE_MANAGED_IMAGE:-rble-managed:dev}
export RBLE_ACCOUNT_IMAGE=${RBLE_ACCOUNT_IMAGE:-rble-accounts:dev}
[[ $(docker context inspect --format '{{.Endpoints.docker.Host}}') == unix://* && -z ${DOCKER_HOST:-} ]] || exit 2
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
export RBLE_DATA_ROOT="$work/store"
export RBLE_CORS_ORIGINS='' RBLE_ADMIN_ORIGIN='' RBLE_INVITE_CODE_FILE='' RBLE_BIND_IP=127.0.0.1
project="rble-check-$(openssl rand -hex 8)"
compose() {
    docker compose --env-file /dev/null -p "$project" -f compose.managed.yaml \
        -f compose.storage.yaml -f "$work/isolated.yaml" "$@"
}
fixture() {
    docker run --rm -i --pull never --network none -u 0:0 --read-only \
        --mount type=bind,src="$work",dst=/fixture \
        --mount type=bind,src="$PWD/scripts/prepare-managed.sh",dst=/work/rble-docker/scripts/prepare-managed.sh,readonly \
        --mount type=bind,src="$PWD/../rble/ops/rble.ini",dst=/work/rble/ops/rble.ini,readonly \
        --entrypoint /bin/bash "$RBLE_MANAGED_IMAGE" -eu
}
cleanup() {
    compose down -v --timeout 10 >/dev/null
    fixture <<'SH'
rm -rf /fixture/store
SH
    rm -r -- "$work"
}
cat > "$work/isolated.yaml" <<'YAML'
services:
  accounts:
    network_mode: none
    ports: !reset []
    restart: "no"
  server:
    network_mode: none
    ports: !reset []
    restart: "no"
YAML
compose config -q
trap cleanup EXIT
fixture <<'SH'
umask 077
cd /fixture
for name in a b; do
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 3 \
      -subj /CN=localhost -addext subjectAltName=DNS:localhost,IP:127.0.0.1 \
      -keyout "$name.key" -out "$name.pem" >/dev/null 2>&1
done
script=/work/rble-docker/scripts/prepare-managed.sh
if bash "$script" /fixture/store a.pem b.key >/dev/null 2>&1; then exit 1; fi
test ! -e store
bash "$script" /fixture/store a.pem a.key
if bash "$script" /fixture/store b.pem b.key >/dev/null 2>&1; then exit 1; fi
cmp store/voice/key.pem a.key
test "$(stat -c %a store/private/key.pem)" = 600
test "$(stat -c %a store/czdb)" = 700
rm -f a.key b.key b.pem
chmod 644 a.pem
SH
echo "PASS private preparation, mismatch and overwrite rejection"
if compose run --rm -T --no-deps --pull never accounts serve >/dev/null 2>&1; then
    echo 'Expected refusal on an absent registry.' >&2
    exit 1
fi
compose run --rm -T --no-deps --pull never accounts init
if compose run --rm -T --no-deps --pull never accounts init >/dev/null 2>&1; then
    echo 'Expected rejection of repeated initialization.' >&2
    exit 1
fi
compose up -d --wait --wait-timeout 80 --no-build --pull never
compose exec -T accounts rble-accounts check
compose exec -T server rble-health
for service in accounts server; do
    id=$(compose ps -q "$service")
    test "$(docker inspect -f '{{.State.Health.Status}} {{.HostConfig.NetworkMode}} {{.Config.User}}' "$id")" = "healthy none 10001:10001"
    port=64738
    if [[ $service == accounts ]]; then port=64739; fi
    docker run --rm --pull never --network "container:$id" --read-only \
        --mount type=bind,src="$work/a.pem",dst=/ca.pem,readonly --entrypoint openssl \
        "$RBLE_MANAGED_IMAGE" s_client -verify_return_error -verify_hostname localhost -CAfile /ca.pem \
        -connect "127.0.0.1:$port" -servername localhost -brief </dev/null >/dev/null 2>&1
done
echo "PASS both services healthy, TLS, no external ports, private persistent data"
compose stop
compose up -d --force-recreate --wait --wait-timeout 80 --no-build --pull never
compose exec -T accounts rble-accounts check
compose exec -T server rble-health
fixture <<'SH'
test -s /fixture/store/private/first-admin.invite
test -s /fixture/store/accounts/registry.sqlite
test -s /fixture/store/voice/rble.sqlite
SH
echo "PASS recreation retained both SQLite databases and bootstrap file"
