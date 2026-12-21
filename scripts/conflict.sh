#!/usr/bin/env bash
# Conflict publishing helpers, sourced by build.sh.
# They read the current entry from: spec key ref S_REMOTE S_URL S_BRANCH

# Plain-text instructions for resolving the current conflict. One source for the
# CONFLICT BASE commit message, the job log and the job summary.
resolve_help() {
  local fetchlines="  git fetch origin"
  if [ -n "$S_URL" ]; then
    fetchlines+=$'\n'"  git remote add $S_REMOTE $S_URL    # ignore 'already exists'"
    fetchlines+=$'\n'"  git fetch $S_REMOTE $S_BRANCH"
  elif [ "$S_REMOTE" = upstream ]; then
    fetchlines+=$'\n'"  git fetch upstream"
  fi

  cat <<MSG
Conflict merging $spec into $STAGING_BRANCH (staging for $STABLE_BRANCH).

Option 1, script (run from the repo root; it fetches, merges, waits for you,
pushes, and triggers the workflow).

Linux / macOS / Git Bash:
  $(resolve_cmd)

Windows (cmd or PowerShell), run these two lines one after the other:
$(resolve_cmd_win | sed 's/^/  /')

Option 2, by hand:
$fetchlines
  git checkout -b fix/$key origin/conflicts/$key
  git merge --no-ff $ref
  git mergetool                      # or edit the files
  git merge --continue
  git push origin HEAD:conflicts/$key

Then run the workflow (or use the Actions tab of $CONTROL_REPO):
  gh workflow run $WF --repo $CONTROL_REPO --ref $CONTROL_BRANCH

After the workflow succeeds, $STABLE_BRANCH is updated manually by rebasing it
onto $STAGING_BRANCH once conflicts are resolved.
MSG
}

# Push the pre-merge state to conflicts/<key> as an empty "CONFLICT BASE" commit
# whose message holds the resolve instructions. HEAD is left unchanged.
publish_conflict() {
  local existing="origin/conflicts/$key" publish=0

  if git rev-parse -q --verify "$existing" >/dev/null; then
    if [[ "$(git log -1 --format=%s "$existing")" != "CONFLICT BASE: "* ]]; then
      warn "conflicts/$key has unfinished work on it, not overwriting"
    elif [ "$(git rev-parse "$existing^{tree}")" = "$(git rev-parse 'HEAD^{tree}')" ]; then
      echo "conflicts/$key base is already up to date"
    else
      publish=1
    fi
  else
    publish=1
  fi
  [ "$publish" = 1 ] || return 0

  git commit -q --allow-empty -m "CONFLICT BASE: $spec" -m "$(resolve_help)"
  git push --force origin "HEAD:refs/heads/conflicts/$key"
  git reset -q --hard HEAD^
}

# Show the instructions in the job log and the job summary on every run that
# hits this conflict, so they are always one click away.
announce_conflict() {
  local help
  help=$(resolve_help)
  echo "::group::How to resolve $spec"
  echo "$help"
  echo "::endgroup::"
  warn "Conflict in $spec. See the job summary for the resolve command."
  {
    echo "### Conflict: \`$spec\`"
    echo '```bash'
    echo "$help"
    echo '```'
    echo
  } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
}
