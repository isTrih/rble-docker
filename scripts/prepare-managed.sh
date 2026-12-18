#!/usr/bin/env bash
# Bootstrap only a NEW Linux data root. No Docker commands, no secret output.
set +x
set -euo pipefail
umask 077
fail() { printf '%s\n' "$1" >&2; exit 1; }
if [[ $EUID != 0 || $# != 3 || $1 != /* || $1 == / ]]; then
    fail 'Run as root on Linux: prepare-managed.sh /new/data/root /path/to/fullchain.pem /path/to/key.pem'
fi
root="${1%/}"
cert="$2"
key="$3"
template="$(dirname "$0")/../../rble/ops/rble.ini"
[[ ! -e $root && ! -L $root ]] || fail 'Refusing to replace an existing data directory.'
[[ -f $template ]] || fail 'Check out the matching rble repository beside rble-docker.'
[[ -s $cert && -s $key ]] || fail 'Supply a certificate chain and an unencrypted key in PEM format.'
openssl x509 -in "$cert" -noout -checkend 86400 >/dev/null 2>&1 || fail 'Certificate missing, expired or expiring soon.'
public_cert=$(openssl x509 -in "$cert" -noout -pubkey 2>/dev/null) || fail 'Invalid certificate.'
public_key=$(openssl pkey -in "$key" -passin pass: -pubout 2>/dev/null) || fail 'Key unreadable or encrypted.'
[[ -n $public_cert && $public_cert == "$public_key" ]] || fail 'Certificate and private key do not match.'
parent=$(dirname -- "$root")
[[ -d $parent && ! -L $parent ]] || fail 'Create a trusted parent directory first.'
staging=$(mktemp -d -- "$parent/.rble-prepare.XXXXXXXX")
trap 'rm -rf -- "$staging"' EXIT
for directory in accounts private voice czdb; do
    install -d -m 0700 -o 10001 -g 10001 "$staging/$directory"
done
for service in private voice; do
    install -m 0600 -o 10001 -g 10001 -- "$cert" "$staging/$service/cert.pem"
    install -m 0600 -o 10001 -g 10001 -- "$key" "$staging/$service/key.pem"
done
# Both services validate the same hostname. They read separate copies so that
# renewing the HTTPS certificate need not interrupt active voice connections.
ini="$staging/voice/rble.ini"
sed -e 's|^host=.*|host=0.0.0.0|' -e 's|^database=.*|database=/data/rble.sqlite|' \
    -e '/^; serverpassword=/d' "$template" > "$ini"
printf '\nsslCert=/data/cert.pem\nsslKey=/data/key.pem\n' >> "$ini"
# The managed service ignores guest credentials. Keep any accidental
# standalone reuse of the INI protected by a unique random guest secret.
fallback=$(openssl rand -hex 24)
[[ ${#fallback} == 48 ]] || fail 'Random generation failed.'
printf 'serverpassword=%s\n' "$fallback" >> "$ini"
unset fallback
chown 10001:10001 "$ini"
mv -Tn -- "$staging" "$root"
[[ ! -d $staging ]] || fail 'The destination appeared during preparation.'
trap - EXIT
echo 'New data directories created. Initialize accounts once, then start both services.'
