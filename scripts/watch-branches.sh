#!/usr/bin/env bash
# Generate watched-branches.yml in the control repo (machine-readable branch list).
set -euo pipefail
source "$(dirname "$0")/lib.sh"

OUTFILE="$CONTROL_DIR/watched-branches.yml"
{
  echo "# Generated from branches.txt"
  echo "target_repo: $TARGET_REPO"
  echo "upstream_repo: $UPSTREAM_REPO"
  echo "stable_branch: $STABLE_BRANCH"
  echo "staging_branch: $STAGING_BRANCH"
  echo "branches:"
  while IFS= read -r line || [ -n "$line" ]; do
    spec="${line%$'\r'}"
    [[ -z "$spec" || "$spec" == \#* ]] && continue
    if [[ "$spec" == *:* ]]; then
      repo="${spec%:*}"
      branch="${spec##*:}"
    else
      repo="$TARGET_REPO"
      branch="$spec"
    fi
    printf '  - spec: "%s"\n' "$spec"
    printf '    repo: "%s"\n' "$repo"
    printf '    branch: "%s"\n' "$branch"
  done < "$CONTROL_DIR/branches.txt"
} > "$OUTFILE"

git -C "$CONTROL_DIR" add watched-branches.yml
git -C "$CONTROL_DIR" diff --cached --quiet -- watched-branches.yml && exit 0
git -C "$CONTROL_DIR" pull -q --rebase origin "$CONTROL_BRANCH" || true
git -C "$CONTROL_DIR" add watched-branches.yml
git -C "$CONTROL_DIR" diff --cached --quiet -- watched-branches.yml && exit 0
git -C "$CONTROL_DIR" commit -q -m "Update watched branches [skip ci]"
push_control || warn "Could not push watched-branches.yml"
