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

# Enable rerere so repeated conflict resolutions can be reused automatically.
git config rerere.enabled true
git config rerere.autoupdate true
if [ -d "$CONTROL_DIR/rr-cache" ]; then
  mkdir -p .git/rr-cache
  cp -a "$CONTROL_DIR/rr-cache/." .git/rr-cache/
  echo "Restored rr-cache from control repo"
fi

git remote add upstream "${UPSTREAM_URL:-https://github.com/$UPSTREAM_REPO.git}"
git fetch upstream
git fetch --prune origin '+refs/heads/*:refs/remotes/origin/*'
