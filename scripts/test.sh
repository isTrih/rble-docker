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
container=$(docker compose ps -q server)
pid=$(docker inspect -f '{{.State.Pid}}' "$container")
in_server sed -i 's/^registerName=Rble$/registerName=Studio/' /data/rble.ini
docker compose kill -s HUP server
for n in {1..30}; do
  if docker compose logs | grep -F 'Rble live settings applied' >/dev/null; then break; fi
  sleep 0.3
done
docker compose logs | grep -F 'Rble live settings applied' >/dev/null
test "$pid" = "$(docker inspect -f '{{.State.Pid}}' "$container")"
in_server sed -i 's/^registerName=Studio$/registerName=Rble/' /data/rble.ini
docker compose kill -s HUP server
check_network
docker compose up --force-recreate -d --wait --wait-timeout 100
test "$(in_server sha256sum /data/rble.ini)" = "$snapshot"
check_network
archive=$(bash scripts/backup.sh | sed -n 's/^Backup: //p')
test -s "$archive"
test "$(stat -c %a "$archive")" = 600
image=$(docker compose images -q server)
# A disposable, anonymous /data volume isolates this recovery drill.
restored=$(docker run -i --rm --network none --cap-drop ALL --entrypoint sh "$image" \
  -ec 'cd /data && tar -xzf - && test -s rble.sqlite && sha256sum /data/rble.ini' < "$archive")
test "$restored" = "$snapshot"
python3 - "$archive" <<'PY'
import sqlite3, sys, tarfile
with tarfile.open(sys.argv[1]) as archive, sqlite3.connect(":memory:") as db:
    db.deserialize(archive.extractfile("./rble.sqlite").read())
    assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
    assert db.execute("SELECT count(*) FROM users WHERE user_id=0").fetchone()[0] == 1
PY
echo "PASS offline archive, isolated restore and SQLite integrity"
check_network
if docker compose logs | grep -E 'serverpassword=|[0-9a-f]{48}' >/dev/null; then
  echo 'Unexpected secret-like data in service logs' >&2
  exit 1
fi
