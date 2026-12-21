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

if command -v gh >/dev/null 2>&1; then
  gh workflow run "$WF" --repo "$CTRL_REPO" --ref "$WFREF" && echo "Workflow triggered." \
    || echo "Pushed. Now run the '$WF' workflow on $CTRL_REPO from its Actions tab."
else
  echo "Pushed. Now run the '$WF' workflow on $CTRL_REPO from its Actions tab."
fi
