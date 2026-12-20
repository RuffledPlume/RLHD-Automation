#!/usr/bin/env bash
# Runs in the target checkout, from the control checkout. Prepares remotes and
# makes a private copy of scripts/ so later steps are unaffected if the control
# repo is updated (e.g. by a rebase) while the job runs.
set -euo pipefail

SCRIPTS="$RUNNER_TEMP/scripts"
OUT="$RUNNER_TEMP/out"
rm -rf "$SCRIPTS" "$OUT"
cp -r "$CONTROL_DIR/scripts" "$SCRIPTS"
mkdir -p "$OUT/resolve"
{ echo "SCRIPTS=$SCRIPTS"; echo "OUT=$OUT"; } >> "$GITHUB_ENV"

git config --global user.name  "dev-bot"
git config --global user.email "dev-bot@users.noreply.github.com"

git remote add upstream "${UPSTREAM_URL:-https://github.com/$UPSTREAM_REPO.git}"
git fetch upstream
git fetch --prune origin '+refs/heads/*:refs/remotes/origin/*'
