@echo off
setlocal
rem Resolve a conflict published by the "Rebuild feature-dev" workflow (Windows).
rem Not meant to be run directly: the workflow prints the full command, which
rem downloads this file and passes these arguments, in this order:
rem
rem   %1  KEY        conflicts/<KEY> branch to work from
rem   %2  REF        ref to merge, e.g. origin/OIT or x-owner__repo/branch
rem   %3  REMOTE     remote that REF lives on (origin for your own fork)
rem   %4  BRANCH     branch name on that remote
rem   %5  URL        git URL for REMOTE, or - when REMOTE is origin
rem   %6  CTRL_REPO  owner/repo of the control repo, for triggering the workflow
rem   %7  WF         workflow file to trigger
rem   %8  WFREF      branch of the control repo to run it on
rem
rem Optional: set MERGETOOL=1 first to launch "git mergetool" after the merge.
rem Keep this file CRLF and ASCII-only (see .gitattributes).

if "%~8"=="" goto usage
set "KEY=%~1"
set "REF=%~2"
set "REMOTE=%~3"
set "BRANCH=%~4"
set "URL=%~5"
if "%URL%"=="-" set "URL="
set "CTRL_REPO=%~6"
set "WF=%~7"
set "WFREF=%~8"

rem Enable rerere so repeated conflict resolutions can be reused automatically.
git config rerere.enabled true >nul 2>nul
git config rerere.autoupdate true >nul 2>nul

git rev-parse -q --verify MERGE_HEAD >nul 2>nul && goto resolve
git rev-parse -q --verify refs/heads/fix/%KEY% >nul 2>nul && goto existing

for /f "delims=" %%L in ('git status --porcelain --untracked-files=no') do (
  echo Working tree has local changes. Commit or stash them before running this script.
  exit /b 1
)

git fetch origin || goto fail
if "%REMOTE%"=="origin" goto fetched
git remote get-url %REMOTE% >nul 2>nul || git remote add %REMOTE% "%URL%"
git fetch %REMOTE% "+refs/heads/%BRANCH%:refs/remotes/%REMOTE%/%BRANCH%" || goto fail
:fetched
git checkout -b fix/%KEY% origin/conflicts/%KEY% || goto fail
git merge --no-ff %REF%
if not errorlevel 1 goto resolve
git rev-parse -q --verify MERGE_HEAD >nul 2>nul || goto mergefail
rem Merge conflict: try rerere auto-resolution before manual tools.
git rerere >nul 2>nul
git diff --name-only --diff-filter=U | findstr . >nul || goto resolve
if "%MERGETOOL%"=="1" git -c mergetool.keepBackup=false mergetool
goto resolve

:existing
echo fix/%KEY% already exists, continuing on it
git checkout fix/%KEY% || goto fail
git rev-parse -q --verify MERGE_HEAD >nul 2>nul && goto resolve
git merge-base --is-ancestor %REF% HEAD >nul 2>nul && goto resolve
echo fix/%KEY% exists but %REF% is not merged and no merge is in progress.
echo Delete the branch and run again: git branch -D fix/%KEY%
exit /b 1

:resolve
git rev-parse -q --verify MERGE_HEAD >nul 2>nul || goto push
git rerere >nul 2>nul
git diff --name-only --diff-filter=U | findstr . >nul || goto autoresolved
echo.
echo Conflicted files:
git diff --name-only --diff-filter=U
echo.
echo Resolve them (mergetool, IDE or editor), save, then continue.
pause
git rerere >nul 2>nul
git grep -nE "^(<<<<<<<|>>>>>>>) " -- . && goto markers
git diff --name-only --diff-filter=U | findstr . >nul && goto unresolved
goto docommit

:autoresolved
echo No unresolved conflicts remain; continuing merge.

:docommit
git add -u || goto fail
git commit --no-edit || goto fail

:push
git push origin HEAD:conflicts/%KEY% || goto fail
where gh >nul 2>nul || goto manual
set "PREV_RUN="
for /f "delims=" %%I in ('gh run list --workflow %WF% --repo %CTRL_REPO% --branch %WFREF% --event workflow_dispatch --limit 1 --json databaseId --jq ".[0].databaseId // empty" 2^>nul') do set "PREV_RUN=%%I"
gh workflow run %WF% --repo %CTRL_REPO% --ref %WFREF% || goto manual
echo Workflow triggered.
set "RUN_ID="
set "WATCH_TRIES=0"

:watchpoll
timeout /t 2 /nobreak >nul
for /f "delims=" %%I in ('gh run list --workflow %WF% --repo %CTRL_REPO% --branch %WFREF% --event workflow_dispatch --limit 1 --json databaseId --jq ".[0].databaseId // empty" 2^>nul') do set "RUN_ID=%%I"
if not "%RUN_ID%"=="" if not "%RUN_ID%"=="%PREV_RUN%" goto watchrun
set "RUN_ID="
set /a WATCH_TRIES+=1
if %WATCH_TRIES% GEQ 15 goto manualwatch
goto watchpoll

:watchrun
echo Waiting for workflow run %RUN_ID%...
gh run watch %RUN_ID% --repo %CTRL_REPO% --exit-status || goto watchfail
echo Workflow succeeded.
call :cleanup
exit /b 0

:manualwatch
echo Could not determine workflow run ID; leaving local fix/%KEY% in place.
exit /b 0

:watchfail
echo Workflow failed. Leaving local fix/%KEY% in place.
echo Inspect: gh run view %RUN_ID% --repo %CTRL_REPO% --log-failed
exit /b 1

:manual
echo Pushed. Now run the %WF% workflow on %CTRL_REPO from its Actions tab.
exit /b 0

:cleanup
for /f "delims=" %%B in ('git branch --show-current 2^>nul') do set "CUR_BRANCH=%%B"
if "%CUR_BRANCH%"=="fix/%KEY%" git checkout -q --detach HEAD >nul 2>nul
git show-ref --verify --quiet refs/heads/fix/%KEY% >nul 2>nul && (
  git branch -D fix/%KEY% >nul 2>nul && echo Deleted local fix/%KEY%
)
git fetch -p origin >nul 2>nul
goto :eof

:markers
echo Conflict markers remain. Fix them and run the command again.
exit /b 1

:unresolved
echo Unresolved conflicts remain. Fix them and run the command again.
git diff --name-only --diff-filter=U
exit /b 1

:usage
echo Not meant to be run directly. Run the command printed by the workflow
echo (job summary, or the CONFLICT BASE commit on the conflicts/ branch).
exit /b 1

:mergefail
echo Merge failed (no conflict state to resolve). Fix the issue above and run again.
exit /b 1

:fail
echo Failed.
exit /b 1
