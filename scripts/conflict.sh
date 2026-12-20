#!/usr/bin/env bash
# Conflict publishing helpers, sourced by build.sh.
# Both functions read the current entry from: spec key ref S_REMOTE S_URL S_BRANCH

# Push the pre-merge state to conflicts/<key> as an empty "CONFLICT BASE" commit
# whose message holds the resolve instructions. HEAD is left unchanged.
publish_conflict() {
  local existing="origin/conflicts/$key" publish=0 fetchlines body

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

  fetchlines="  git fetch origin"
  if [ -n "$S_URL" ]; then
    fetchlines+=$'\n'"  git remote add $S_REMOTE $S_URL    # ignore 'already exists'"
    fetchlines+=$'\n'"  git fetch $S_REMOTE $S_BRANCH"
  elif [ "$S_REMOTE" = upstream ]; then
    fetchlines+=$'\n'"  git fetch upstream"
  fi

  body=$(cat <<MSG
Conflict merging $spec into $TARGET_BRANCH.

Scripted (run from the repo root):
  $(resolve_cmd_sh "$key")
Windows:
  $(resolve_cmd_bat "$key")

By hand:
$fetchlines
  git checkout -b fix/$key origin/conflicts/$key
  git merge --no-ff $ref
  git mergetool                      # or edit the files
  git merge --continue
  git push origin HEAD:conflicts/$key
  gh workflow run $WF --repo $CONTROL_REPO --ref $CONTROL_BRANCH   # or Actions tab on $CONTROL_REPO
MSG
)

  git commit -q --allow-empty -m "CONFLICT BASE: $spec" -m "$body"
  git push --force origin "HEAD:refs/heads/conflicts/$key"
  git reset -q --hard HEAD^
  notice "Conflict in $spec. See the job summary for the resolve command."
}

# Generate resolve/<key>.sh and .bat (variables header + template body) into
# $OUT/resolve, and add the commands to the job summary.
make_resolve_scripts() {
  local url="$S_URL" out="$OUT/resolve" tpl="$SCRIPTS/templates"
  if [ -z "$url" ] && [ "$S_REMOTE" = upstream ]; then
    url=$(git remote get-url upstream)
  fi

  {
    echo '#!/usr/bin/env bash'
    echo "# Resolve conflict: $spec"
    printf 'KEY=%q\nREF=%q\nREMOTE=%q\nBRANCH=%q\nURL=%q\nWF=%q\nWFREF=%q\nCTRL_REPO=%q\n' \
      "$key" "$ref" "$S_REMOTE" "$S_BRANCH" "$url" "$WF" "$CONTROL_BRANCH" "$CONTROL_REPO"
    cat "$tpl/resolve-body.sh"
  } > "$out/$key.sh"

  {
    echo '@echo off'
    echo 'setlocal'
    echo "rem Resolve conflict: $spec"
    echo "set \"KEY=$key\""
    echo "set \"REF=$ref\""
    echo "set \"REMOTE=$S_REMOTE\""
    echo "set \"BRANCH=$S_BRANCH\""
    echo "set \"URL=$url\""
    echo "set \"WF=$WF\""
    echo "set \"WFREF=$CONTROL_BRANCH\""
    echo "set \"CTRL_REPO=$CONTROL_REPO\""
    cat "$tpl/resolve-body.bat"
  } > "$out/$key.bat"
  sed -i 's/$/\r/' "$out/$key.bat"

  {
    echo "### Conflict: \`$spec\`"
    echo
    echo 'Linux / macOS / Git Bash:'
    echo '```bash'
    resolve_cmd_sh "$key"
    echo '```'
    echo 'Windows (cmd):'
    echo '```bat'
    resolve_cmd_bat "$key"
    echo '```'
    echo
  } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
}
