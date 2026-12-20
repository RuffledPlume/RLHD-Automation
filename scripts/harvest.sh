#!/usr/bin/env bash
# Turn each resolved conflicts/<key> branch (in the target repo) into
# patches/<key>.patch in the control repo, then delete the conflicts branch
# (only after the patch is pushed).
set -euo pipefail
source "$(dirname "$0")/lib.sh"

# Recreate the marker state CI produced for a conflict, then diff it against the
# resolved tip. The feature ref gets the same name as in CI, so the conflict
# marker labels match and the patch applies cleanly in later builds.
make_patch() {  # <base> <merge> <tip> <feature-ref> <outfile>
  local base="$1" merge="$2" tip="$3" fbref="$4" out="$5" h
  h=$(mktemp -d)
  git clone -q --no-checkout "$PWD" "$h"
  (
    cd "$h"
    git checkout -q --detach "$base"
    git update-ref "refs/remotes/$fbref" "$merge^2"
    git merge --no-ff --no-edit "$fbref" >/dev/null 2>&1 || true
    git add -A
    git commit -q --allow-empty --no-edit -m markers
    git diff --binary HEAD "$tip" > "$out"
  )
  rm -rf "$h"
}

mkdir -p "$CONTROL_DIR/patches"
harvested=""

for cref in $(git for-each-ref --format='%(refname:short)' refs/remotes/origin/conflicts/); do
  key="${cref#origin/conflicts/}"
  tip=$(git rev-parse "$cref")
  base=$(git log --first-parent -1 --format=%H --grep='^CONFLICT BASE: ' "$cref")

  if [ -z "$base" ]; then
    warn "$cref has no CONFLICT BASE commit, ignored"; continue
  fi
  [ "$tip" = "$base" ] && continue   # still waiting for your fix

  merge=$(git rev-list --merges --first-parent -n1 "$base..$cref")
  if [ -z "$merge" ]; then
    warn "$cref has no merge commit yet, ignored"; continue
  fi
  if git grep -qE '^(<<<<<<<|>>>>>>>) ' "$tip" -- . ; then
    warn "$cref still contains conflict markers, ignored"; continue
  fi

  subject=$(git log -1 --format=%s "$base")
  resolve_spec "${subject#CONFLICT BASE: }"

  make_patch "$base" "$merge" "$tip" "$S_REF" "$CONTROL_DIR/patches/$key.patch"
  git -C "$CONTROL_DIR" rm -q --ignore-unmatch -- "resolve/$key.sh" "resolve/$key.bat"
  harvested="$harvested $key"
  echo "Created patches/$key.patch"
done

# Persist newly recorded rerere resolutions back to the control repo so the
# workflow can auto-resolve the same conflicts on later runs.
if [ -d .git/rr-cache ]; then
  rm -rf "$CONTROL_DIR/rr-cache"
  cp -a .git/rr-cache "$CONTROL_DIR/rr-cache"
  git -C "$CONTROL_DIR" add -A rr-cache
fi

[ -z "$harvested" ] && { git -C "$CONTROL_DIR" diff --cached --quiet || git -C "$CONTROL_DIR" commit -q -m "Update rerere cache [skip ci]"; exit 0; }

git -C "$CONTROL_DIR" add patches
git -C "$CONTROL_DIR" commit -q -m "Add resolution patches:$harvested [skip ci]"
if ! push_control; then
  err "Could not push patches; conflicts branches left in place"
  exit 1
fi

# Only now is it safe to remove the conflicts branches
for key in $harvested; do
  git push origin --delete "conflicts/$key" || true
done
