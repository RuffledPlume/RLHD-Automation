set -euo pipefail

if ! git rev-parse -q --verify MERGE_HEAD >/dev/null; then
  if git rev-parse -q --verify "refs/heads/fix/$KEY" >/dev/null; then
    echo "fix/$KEY already exists, continuing on it"
    git checkout "fix/$KEY"
  else
    git fetch origin
    if [ "$REMOTE" != origin ]; then
      git remote get-url "$REMOTE" >/dev/null 2>&1 || git remote add "$REMOTE" "$URL"
      git fetch "$REMOTE" "+refs/heads/$BRANCH:refs/remotes/$REMOTE/$BRANCH"
    fi
    git checkout -b "fix/$KEY" "origin/conflicts/$KEY"
    git merge --no-ff "$REF" || true
    if [ "${MERGETOOL:-0}" = 1 ]; then
      git -c mergetool.keepBackup=false mergetool || true
    fi
  fi
fi

if git rev-parse -q --verify MERGE_HEAD >/dev/null; then
  echo
  echo "Conflicted files:"
  git diff --name-only --diff-filter=U
  echo
  read -r -p "Resolve them (mergetool, IDE or editor), save, then press Enter... " _
  if git grep -nE '^(<<<<<<<|>>>>>>>) ' -- . ; then
    echo "Conflict markers remain. Fix them and run this script again." >&2
    exit 1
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
