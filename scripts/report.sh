#!/usr/bin/env bash
# Fail the run if any branches.txt entry was skipped, so it shows red.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

if [ -s "$OUT/failed.txt" ]; then
  err "Needs attention: $(paste -sd' ' "$OUT/failed.txt")"
  exit 1
fi
