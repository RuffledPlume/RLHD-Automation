#!/usr/bin/env bash
# Reset STAGING_BRANCH to the upstream default branch and merge every entry of
# branches.txt in order. Conflicts are resolved from patches/ when possible,
# otherwise published to conflicts/<key> for you to resolve.
# Skipped entries are listed in $OUT/failed.txt (see report.sh).
set -euo pipefail
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/conflict.sh"

git remote set-head upstream --auto
basebranch=$(git symbolic-ref --short refs/remotes/upstream/HEAD)
echo "Building from $basebranch onto $STAGING_BRANCH (stable: $STABLE_BRANCH)"
git checkout -q -B "$STAGING_BRANCH" "$basebranch"

: > "$OUT/failed.txt"
mark_failed() { echo "$1" >> "$OUT/failed.txt"; }

# Make sure the branch can be fetched and shares history with the base
check_spec() {
  if ! fetch_spec; then
    warn "Could not fetch $spec, skipped"; return 1
  fi
  if ! git rev-parse --verify -q "refs/remotes/$ref" >/dev/null; then
    warn "$spec not found, skipped"; return 1
  fi
  if ! git merge-base HEAD "refs/remotes/$ref" >/dev/null 2>&1; then
    warn "$spec shares no history with $basebranch, skipped"; return 1
  fi
}

# Apply the saved resolution patch to the merge in progress. 0 = resolved and committed
try_patch() {
  local patch="$CONTROL_DIR/patches/$key.patch" cfiles
  [ -f "$patch" ] || return 1
  mapfile -t cfiles < <(git diff --name-only --diff-filter=U)
  git apply --whitespace=nowarn "$patch" || return 1
  grep -sqE '^(<<<<<<<|>>>>>>>) ' "${cfiles[@]}" && return 1
  git add -A
  git commit -q --no-edit
}

while read -r line <&3; do
  spec="${line%$'\r'}"
  [[ -z "$spec" || "$spec" == \#* ]] && continue

  resolve_spec "$spec"
  ref="$S_REF"; key="$S_KEY"

  check_spec || { mark_failed "$spec"; continue; }

  git merge --no-ff --no-edit "$ref" && continue

  if try_patch; then
    echo "Applied resolution patch for $spec"
    continue
  fi

  # Try rerere auto-resolution before publishing a conflict branch.
  git rerere >/dev/null 2>&1 || true
  if ! git diff --name-only --diff-filter=U | grep -q .; then
    git add -A
    git commit -q --no-edit
    echo "Auto-resolved conflict for $spec using rerere"
    continue
  fi

  if [ -f "$CONTROL_DIR/patches/$key.patch" ]; then
    warn "Patch for $spec is stale"
  else
    warn "Conflict in $spec, no patch yet"
  fi

  # Back to the pre-merge state, then publish it for resolving
  git merge --abort || true
  git reset -q --hard
  publish_conflict
  announce_conflict
  mark_failed "$spec"
done 3< "$CONTROL_DIR/branches.txt"

git push --force origin "$STAGING_BRANCH"
