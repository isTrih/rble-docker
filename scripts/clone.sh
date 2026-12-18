#!/usr/bin/env bash
# Fetch only the pinned Rble server. Do not follow a moving release branch.
set -euo pipefail
[[ $1 =~ ^[0-9a-f]{40}$ ]]
git init -q
git remote add origin https://github.com/isTrih/rble.git
git fetch --depth=1 origin "$1"
git checkout --quiet --detach FETCH_HEAD
git rev-parse HEAD > REVISION
test "$(cat REVISION)" = "$1"
git submodule update --init --depth=1 --jobs 4
