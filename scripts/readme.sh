#!/usr/bin/env bash
# Generate README.md in the control repo describing the current integration state.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

README="$CONTROL_DIR/README.md"
FAILED="$OUT/failed.txt"
[[ -f "$FAILED" ]] || FAILED=""

is_failed() {
  local spec="$1"
  [ -n "$FAILED" ] && grep -Fqx "$spec" "$FAILED"
}

pr_link() {
  local spec="$1" owner branch repo
  if [[ "$spec" == *:* ]]; then
    repo="${spec%:*}"
    branch="${spec##*:}"
  else
    repo="$TARGET_REPO"
    branch="$spec"
  fi
  owner="${repo%%/*}"

  # Look for a PR in the upstream repo from this fork branch.
  local json url title num
  json=$(gh pr list --repo "$UPSTREAM_REPO" --head "${owner}:${branch}" --state all \
    --json number,title,url --limit 1 2>/dev/null || true)
  url=$(printf '%s' "$json" | jq -r '.[0].url // empty' 2>/dev/null || true)
  title=$(printf '%s' "$json" | jq -r '.[0].title // empty' 2>/dev/null || true)
  num=$(printf '%s' "$json" | jq -r '.[0].number // empty' 2>/dev/null || true)
  if [ -n "$url" ]; then
    printf ' [PR #%s](%s)' "$num" "$url"
    return 0
  fi

  # Fall back: PR in the target repo.
  json=$(gh pr list --repo "$TARGET_REPO" --head "${owner}:${branch}" --state all \
    --json number,title,url --limit 1 2>/dev/null || true)
  url=$(printf '%s' "$json" | jq -r '.[0].url // empty' 2>/dev/null || true)
  num=$(printf '%s' "$json" | jq -r '.[0].number // empty' 2>/dev/null || true)
  if [ -n "$url" ]; then
    printf ' [PR #%s](%s)' "$num" "$url"
  fi
}

branch_link() {
  local spec="$1" repo branch url
  if [[ "$spec" == *:* ]]; then
    repo="${spec%:*}"
    branch="${spec##*:}"
  else
    repo="$TARGET_REPO"
    branch="$spec"
  fi
  if [[ "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
    url="https://github.com/${repo}/tree/${branch}"
    printf '[`%s`](%s)' "$spec" "$url"
  else
    printf '`%s`' "$spec"
  fi
}

{
  cat <<EOF
# RLHD-Automation

Automated integration builds for [\`${TARGET_REPO}\`](https://github.com/${TARGET_REPO}).

> **Warning: staging/unstable.** The \`${STAGING_BRANCH}\` branch is force-pushed by automation and may be rebuilt, rewritten, or temporarily broken at any time. Do not base work on it.
>
> The stable, user-facing branch is \`${STABLE_BRANCH}\`. It is updated manually by rebasing onto \`${STAGING_BRANCH}\` after conflicts are resolved and the build is verified.

## Branches

| Role | Branch |
| --- | --- |
| Stable (user-facing) | [\`${STABLE_BRANCH}\`](https://github.com/${TARGET_REPO}/tree/${STABLE_BRANCH}) |
| Staging (automation) | [\`${STAGING_BRANCH}\`](https://github.com/${TARGET_REPO}/tree/${STAGING_BRANCH}) |
| Upstream | [\`${UPSTREAM_REPO}\`](https://github.com/${UPSTREAM_REPO}) |

## Merged feature branches

The workflow merges the following branches (in order) on top of \`${UPSTREAM_REPO}\` into \`${STAGING_BRANCH}\`:

EOF

  while IFS= read -r line || [ -n "$line" ]; do
    spec="${line%$'\r'}"
    [[ -z "$spec" || "$spec" == \#* ]] && continue
    status="merged into staging"
    if is_failed "$spec"; then
      status="conflict / needs resolution"
    fi
    printf -- '- %s%s — %s\n' "$(branch_link "$spec")" "$(pr_link "$spec")" "$status"
  done < "$CONTROL_DIR/branches.txt"

  cat <<EOF

## How it works

- Source list: [\`branches.txt\`](./branches.txt)
- Workflow: [\`.github/workflows/feature-merge.yml\`](./.github/workflows/feature-merge.yml)
- On conflict, the workflow publishes a \`conflicts/<key>\` branch in \`${TARGET_REPO}\` with resolve instructions and a local helper script.
- Resolved conflicts are harvested into \`patches/\` and reused by future builds.
- After the staging build is clean, \`${STABLE_BRANCH}\` is manually rebased onto \`${STAGING_BRANCH}\`.

_This README is generated from \`branches.txt\` during rebuilds._
EOF
} > "$README"

git -C "$CONTROL_DIR" add README.md
git -C "$CONTROL_DIR" diff --cached --quiet -- README.md && exit 0
git -C "$CONTROL_DIR" pull -q --rebase origin "$CONTROL_BRANCH" || true
git -C "$CONTROL_DIR" add README.md
git -C "$CONTROL_DIR" diff --cached --quiet -- README.md && exit 0
git -C "$CONTROL_DIR" commit -q -m "Update README [skip ci]"
push_control || warn "Could not push README update"
