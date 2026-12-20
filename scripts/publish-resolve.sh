#!/usr/bin/env bash
# Commit the generated resolve/*.sh and *.bat helpers to the control repo.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

compgen -G "$OUT/resolve/*" >/dev/null || exit 0

cd "$CONTROL_DIR"
git pull -q --rebase origin "$CONTROL_BRANCH" || true
mkdir -p resolve
cp "$OUT"/resolve/* resolve/
git add resolve
git diff --cached --quiet && exit 0

git commit -q -m "Update resolve scripts [skip ci]"
push_control || warn "Could not push resolve scripts"
