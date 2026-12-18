#!/usr/bin/env bash
# No login attempts. Requires allowping=true on the internal listener.
set -euo pipefail
exec 3<>/dev/udp/127.0.0.1/64738
printf '\0\0\0\0RblePing' >&3
bytes=$(timeout 3 dd bs=24 count=1 status=none <&3 | wc -c)
test "$bytes" = 24
