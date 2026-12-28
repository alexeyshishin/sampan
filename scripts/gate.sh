#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
PATH="$PATH:$HOME/.blood/bin"

blood check

if ! blood --json lint | jq -e '.warnings == 0 and .advice == 0' >/dev/null; then
    blood lint
    exit 1
fi

blood lint --dead
blood test
blood run fmtcheck.main
