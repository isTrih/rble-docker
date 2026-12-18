#!/usr/bin/env bash
set -euo pipefail
xargs -r apt-get install -y --no-install-recommends < ops/build-packages.txt
TESTS=OFF JOBS=2 bash ops/build.sh
