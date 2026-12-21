#!/usr/bin/env bash
# Resolve a conflict published by the "Rebuild feature-dev" workflow.
# Not meant to be run directly: the workflow prints the full command, which
# downloads this file and sets the variables below.
#
#   KEY        conflicts/<KEY> branch to work from
#   REF        ref to merge, e.g. origin/OIT or x-owner__repo/branch
#   REMOTE     remote that REF lives on (origin for your own fork)
#   BRANCH     branch name on that remote
#   URL        git URL for REMOTE if it is not origin (may be empty)
#   CTRL_REPO  owner/repo of the control repo, for triggering the workflow
#   WF, WFREF  workflow file and branch to trigger
#
# Optional: MERGETOOL=1 launches `git mergetool` after the merge.
set -euo pipefail

: "${KEY:?run the command printed by the workflow}" "${REF:?}" "${REMOTE:?}" "${BRANCH:?}"
: "${CTRL_REPO:?}" "${WF:?}" "${WFREF:?}"
URL="${URL-}"

# Enable rerere so repeated conflict resolutions can be reused automatically.
git config rerere.enabled true >/dev/null 2>&1 || true
git config rerere.autoupdate true >/dev/null 2>&1 || true

if ! git rev-parse -q --verify MERGE_HEAD >/dev/null; then
  if git rev-parse -q --verify "refs/heads/fix/$KEY" >/dev/null; then
    echo "fix/$KEY already exists, continuing on it"
    git checkout "fix/$KEY"
    if ! git rev-parse -q --verify MERGE_HEAD >/dev/null && ! git merge-base --is-ancestor "$REF" HEAD >/dev/null 2>&1; then
      echo "fix/$KEY exists but $REF is not merged and no merge is in progress." >&2
      echo "Delete the branch and run again: git branch -D fix/$KEY" >&2
      exit 1
    fi
  else
    if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
      echo "Working tree has local changes. Commit or stash them before running this script." >&2
      exit 1
    fi
    git fetch origin
    if [ "$REMOTE" != origin ]; then
      git remote get-url "$REMOTE" >/dev/null 2>&1 || git remote add "$REMOTE" "$URL"
      git fetch "$REMOTE" "+refs/heads/$BRANCH:refs/remotes/$REMOTE/$BRANCH"
    fi
    git checkout -b "fix/$KEY" "origin/conflicts/$KEY"
    if git merge --no-ff "$REF"; then
      : # clean merge
    else
      # Pick up any rerere auto-resolutions before falling back to manual tools.
      git rerere >/dev/null 2>&1 || true
      if [ "${MERGETOOL:-0}" = 1 ] && git diff --name-only --diff-filter=U | grep -q .; then
        git -c mergetool.keepBackup=false mergetool || true
      fi
      if ! git rev-parse -q --verify MERGE_HEAD >/dev/null; then
        echo "Merge failed (no conflict state to resolve). Fix the issue above and run again." >&2
        exit 1
      fi
    fi
  fi
fi

if git rev-parse -q --verify MERGE_HEAD >/dev/null; then
  # Pick up any rerere auto-resolutions.
  git rerere >/dev/null 2>&1 || true

  conflicts=$(git diff --name-only --diff-filter=U)
  if [ -z "$conflicts" ]; then
    echo "No unresolved conflicts remain; continuing merge."
  else
    echo
    echo "Conflicted files:"
    echo "$conflicts"
    echo
    read -r -p "Resolve them (mergetool, IDE or editor), save, then press Enter... " _
    # Pick up resolutions made while paused (including rerere recordings).
    git rerere >/dev/null 2>&1 || true
    if git grep -nE '^(<<<<<<<|>>>>>>>) ' -- . ; then
      echo "Conflict markers remain. Fix them and run the command again." >&2
      exit 1
    fi
    conflicts=$(git diff --name-only --diff-filter=U)
    if [ -n "$conflicts" ]; then
      echo "Unresolved conflicts remain. Fix them and run the command again." >&2
      echo "$conflicts" >&2
      exit 1
    fi
  fi
  git add -u
  GIT_EDITOR=true git merge --continue
fi

git push origin "HEAD:conflicts/$KEY"

cleanup_local() {
  local cur
  cur=$(git branch --show-current 2>/dev/null || true)
  if [ "$cur" = "fix/$KEY" ]; then
    git checkout -q --detach HEAD 2>/dev/null || true
  fi
  if git show-ref --verify --quiet "refs/heads/fix/$KEY"; then
    git branch -D "fix/$KEY" >/dev/null 2>&1 && echo "Deleted local fix/$KEY" || true
  fi
  git fetch -p origin >/dev/null 2>&1 || true
}

if command -v gh >/dev/null 2>&1; then
  prev_run=$(gh run list --workflow "$WF" --repo "$CTRL_REPO" --branch "$WFREF" --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId // empty' 2>/dev/null || true)
  if gh workflow run "$WF" --repo "$CTRL_REPO" --ref "$WFREF"; then
    echo "Workflow triggered."
    run_id=""
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
      sleep 2
      run_id=$(gh run list --workflow "$WF" --repo "$CTRL_REPO" --branch "$WFREF" --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId // empty' 2>/dev/null || true)
      [ -n "$run_id" ] && [ "$run_id" != "$prev_run" ] && break
      run_id=""
    done
    if [ -n "$run_id" ]; then
      echo "Waiting for workflow run $run_id..."
      if gh run watch "$run_id" --repo "$CTRL_REPO" --exit-status; then
        echo "Workflow succeeded."
        cleanup_local
      else
        echo "Workflow failed. Leaving local fix/$KEY in place." >&2
        echo "Inspect: gh run view $run_id --repo $CTRL_REPO --log-failed" >&2
        exit 1
      fi
    else
      echo "Could not determine workflow run ID; leaving local fix/$KEY in place."
    fi
  else
    echo "Pushed. Now run the '$WF' workflow on $CTRL_REPO from its Actions tab."
  fi
else
  echo "Pushed. Now run the '$WF' workflow on $CTRL_REPO from its Actions tab."
fi
