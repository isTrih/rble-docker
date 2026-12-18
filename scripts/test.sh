#!/usr/bin/env bash
# Run only on a fresh, disposable Compose project with default port mappings.
set -euo pipefail
in_server() { docker compose exec -T server "$@"; }
check_network() {
  test "$(docker compose port server 64738)" = '127.0.0.1:64738'
  test "$(docker compose port --protocol udp server 64738)" = '127.0.0.1:64738'
  python3 - <<'PY'
import secrets, socket, ssl, struct
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
    udp.settimeout(4)
    udp.connect(("127.0.0.1", 64738))
    stamp = secrets.token_bytes(8)
    udp.send(bytes(4) + stamp)
    packet = udp.recv(1024)
    assert len(packet) == 24 and packet[4:12] == stamp
    assert struct.unpack_from("!I", packet, 16)[0] == 100
cert = ssl.get_server_certificate(("127.0.0.1", 64738), timeout=5)
assert "BEGIN CERTIFICATE" in cert
PY
}
test "$(in_server id -u)" = 10001
test "$(in_server stat -c %a /data/rble.ini)" = 600
in_server test -s /data/rble.sqlite
in_server grep -Eq '^serverpassword=[0-9a-f]{48}$' /data/rble.ini
in_server rble-server --version
in_server cat /usr/local/share/doc/rble/REVISION
check_network
snapshot=$(in_server sha256sum /data/rble.ini)
docker compose up --force-recreate -d --wait --wait-timeout 100
test "$(in_server sha256sum /data/rble.ini)" = "$snapshot"
check_network
if docker compose logs | grep -E 'serverpassword=|[0-9a-f]{48}' >/dev/null; then
  echo 'Unexpected secret-like data in service logs' >&2
  exit 1
fi
