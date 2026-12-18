#!/usr/bin/env bash
set -euo pipefail
umask 077
config=/data/rble.ini
if [[ ! -e "$config" ]]; then
  # Persist the first guest secret in the private volume, never in the log.
  temp=$(mktemp /data/.rble.ini.XXXXXX)
  trap 'rm -f "$temp"' EXIT
  sed -e 's|^host=.*|host=0.0.0.0|' \
      -e 's|^database=.*|database=/data/rble.sqlite|' \
      -e '/^; serverpassword=/d' /etc/rble/template.ini > "$temp"
  password=$(openssl rand -hex 24)
  [[ ${#password} == 48 ]]
  printf 'serverpassword=%s\n' "$password" >> "$temp"
  # A concurrent launch must never replace a configuration already in use.
  ln "$temp" "$config"
  rm -f "$temp"
  trap - EXIT
  echo "Created private /data/rble.ini with a unique guest password."
fi
if [[ ! -r "$config" || ! -s "$config" ]]; then
  echo "Cannot read a non-empty /data/rble.ini as UID 10001." >&2
  exit 1
fi
exec /usr/local/bin/rble-server -ini "$config" "$@"
