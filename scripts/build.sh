#!/usr/bin/env bash
set -euo pipefail
xargs -r apt-get install -y --no-install-recommends < ops/build-packages.txt
install -d -o nobody -g nogroup build
runuser -u nobody -- env TESTS=OFF JOBS=2 bash ops/build.sh
