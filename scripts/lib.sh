#!/usr/bin/env bash
# Shared helpers. Sourced by the other scripts; not meant to be executed.
#
# Two repos are involved:
#   control = the repo this workflow runs in ($GITHUB_REPOSITORY, checked out at
#             $CONTROL_DIR): scripts, branches.txt, patches/
#   target  = $TARGET_REPO, checked out in the current directory: feature
#             branches, $TARGET_BRANCH and conflicts/*. "origin" is the target.

: "${CONTROL_DIR:?CONTROL_DIR not set}"
: "${TARGET_REPO:?TARGET_REPO not set}"
CONTROL_REPO="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY not set}"
CONTROL_BRANCH="${CONTROL_BRANCH:-main}"
STABLE_BRANCH="${STABLE_BRANCH:-feature-dev}"
STAGING_BRANCH="${STAGING_BRANCH:-${TARGET_BRANCH:-feature-dev-staging}}"
# Backward compat for older workflows/scripts.
TARGET_BRANCH="$STAGING_BRANCH"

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

# Remote URL for the current entry ("" for origin)
spec_url() {
  if [ -n "$S_URL" ]; then
    printf '%s' "$S_URL"
  elif [ "$S_REMOTE" = upstream ]; then
    git remote get-url upstream
  fi
}

# One-line command (bash: Linux, macOS, Git Bash) that downloads
# scripts/resolve.sh from the control repo and runs it for the current entry.
# Uses the GitHub CLI so it also works when the control repo is private.
# Needs: key ref S_REMOTE S_URL S_BRANCH
resolve_cmd() {
  local url
  url=$(spec_url)
  printf 'gh api "repos/%s/contents/scripts/resolve.sh?ref=%s" -H "Accept: application/vnd.github.raw" > .git/resolve.sh && KEY=%q REF=%q REMOTE=%q BRANCH=%q URL=%q CTRL_REPO=%q WF=%q WFREF=%q bash .git/resolve.sh' \
    "$CONTROL_REPO" "$CONTROL_BRANCH" "$key" "$ref" "$S_REMOTE" "$S_BRANCH" "$url" "$CONTROL_REPO" "$WF" "$CONTROL_BRANCH"
}

# Same for Windows. Two lines, run one after the other (works in cmd and in
# PowerShell; they cannot be joined because Windows PowerShell 5.1 has no "&&").
# The download is wrapped in "cmd /c" so the ">" redirect is done by cmd: a
# PowerShell 5.1 redirect would re-encode the file as UTF-16, which cmd cannot
# run. The header has no space so the argument needs no inner quotes.
# The URL slot is "-" when there is none (an empty argument gets lost).
resolve_cmd_win() {
  local url
  url=$(spec_url)
  [ -n "$url" ] || url="-"
  printf 'cmd /c "gh api repos/%s/contents/scripts/resolve.bat?ref=%s -H Accept:application/vnd.github.raw > .git\\resolve.bat"\n' \
    "$CONTROL_REPO" "$CONTROL_BRANCH"
  printf '.git\\resolve.bat "%s" "%s" "%s" "%s" "%s" "%s" "%s" "%s"\n' \
    "$key" "$ref" "$S_REMOTE" "$S_BRANCH" "$url" "$CONTROL_REPO" "$WF" "$CONTROL_BRANCH"
}
