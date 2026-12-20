#!/usr/bin/env bash
# Shared helpers. Sourced by the other scripts; not meant to be executed.
#
# Two repos are involved:
#   control = the repo this workflow runs in ($GITHUB_REPOSITORY, checked out at
#             $CONTROL_DIR): scripts, branches.txt, patches/, resolve/
#   target  = $TARGET_REPO, checked out in the current directory: feature
#             branches, $TARGET_BRANCH and conflicts/*. "origin" is the target.

: "${CONTROL_DIR:?CONTROL_DIR not set}"
: "${TARGET_REPO:?TARGET_REPO not set}"
CONTROL_REPO="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY not set}"
CONTROL_BRANCH="${CONTROL_BRANCH:-main}"
TARGET_BRANCH="${TARGET_BRANCH:-feature-dev}"

# Workflow file name (e.g. feature-merge.yml), used in "run the workflow" hints
WF="${GITHUB_WORKFLOW_REF:-}"
WF="${WF#*/.github/workflows/}"
WF="${WF%%@*}"

notice() { echo "::notice::$*"; }
warn()   { echo "::warning::$*"; }
err()    { echo "::error::$*"; }

# Repo/branch name -> string that is safe in branch names and file names
san() { local s="${1//\//__}"; printf '%s' "${s//[^A-Za-z0-9._-]/_}"; }

# resolve_spec "<spec>"
#   spec: "branch" | "owner/repo:branch" | "<git url>:branch"
#   The target repo (owner/repo == $TARGET_REPO) is treated as origin.
#   Sets: S_REMOTE S_URL S_BRANCH S_REF S_KEY
resolve_spec() {
  local spec="$1" repo r
  if [[ "$spec" == *:* ]]; then
    repo="${spec%:*}"
    S_BRANCH="${spec##*:}"
  else
    repo="origin"
    S_BRANCH="$spec"
  fi

  r="${repo%.git}"
  if [[ "${r,,}" == "${TARGET_REPO,,}" ]]; then
    repo="origin"
  fi

  S_URL=""
  case "$repo" in
    origin|upstream)
      S_REMOTE="$repo"
      ;;
    *)
      S_REMOTE="x-$(san "$repo")"
      if [[ "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
        S_URL="https://github.com/${repo%.git}.git"
      else
        S_URL="$repo"
      fi
      ;;
  esac

  S_REF="$S_REMOTE/$S_BRANCH"
  if [ "$S_REMOTE" = origin ]; then
    S_KEY="${S_BRANCH//\//__}"
  else
    S_KEY="$(san "$repo")--$(san "$S_BRANCH")"
  fi
}

# Fetch just the one branch of a foreign repo (origin/upstream are already fetched)
fetch_spec() {
  [ -z "$S_URL" ] && return 0
  git remote get-url "$S_REMOTE" >/dev/null 2>&1 || git remote add "$S_REMOTE" "$S_URL"
  git fetch -q --no-tags "$S_REMOTE" \
    "+refs/heads/$S_BRANCH:refs/remotes/$S_REMOTE/$S_BRANCH" </dev/null
}

# Push the CONTROL repo's branch, rebasing and retrying if it moved meanwhile
push_control() {
  local i
  for i in 1 2 3; do
    git -C "$CONTROL_DIR" push origin "HEAD:$CONTROL_BRANCH" && return 0
    git -C "$CONTROL_DIR" pull -q --rebase origin "$CONTROL_BRANCH"
  done
  return 1
}

# Commands that fetch and run a generated resolve script from the control repo.
# Uses the GitHub CLI so it also works when the control repo is private.
resolve_cmd_sh()  { echo "gh api repos/$CONTROL_REPO/contents/resolve/$1.sh -H \"Accept: application/vnd.github.raw\" > .git/resolve.sh && bash .git/resolve.sh"; }
resolve_cmd_bat() { echo "gh api repos/$CONTROL_REPO/contents/resolve/$1.bat -H \"Accept: application/vnd.github.raw\" > .git\\resolve.bat && .git\\resolve.bat"; }
