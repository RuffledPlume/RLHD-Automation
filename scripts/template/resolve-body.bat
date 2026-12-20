git rev-parse -q --verify MERGE_HEAD >nul 2>nul && goto resolve
git rev-parse -q --verify refs/heads/fix/%KEY% >nul 2>nul
if not errorlevel 1 (
  echo fix/%KEY% already exists, continuing on it
  git checkout fix/%KEY% || goto fail
  goto resolve
)

git fetch origin || goto fail
if "%REMOTE%"=="origin" goto fetched
git remote get-url %REMOTE% >nul 2>nul || git remote add %REMOTE% "%URL%"
git fetch %REMOTE% "+refs/heads/%BRANCH%:refs/remotes/%REMOTE%/%BRANCH%" || goto fail
:fetched
git checkout -b fix/%KEY% origin/conflicts/%KEY% || goto fail
git merge --no-ff %REF%
if "%MERGETOOL%"=="1" git -c mergetool.keepBackup=false mergetool

:resolve
git rev-parse -q --verify MERGE_HEAD >nul 2>nul || goto push
echo.
echo Conflicted files:
git diff --name-only --diff-filter=U
echo.
echo Resolve them (mergetool, IDE or editor), save, then continue.
pause
git grep -nE "^(<<<<<<<|>>>>>>>) " -- . && goto markers
git add -u || goto fail
git -c core.editor=true merge --continue || goto fail

:push
git push origin HEAD:conflicts/%KEY% || goto fail
where gh >nul 2>nul
if errorlevel 1 goto manual
gh workflow run %WF% --repo %CTRL_REPO% --ref %WFREF% || goto manual
echo Workflow triggered.
exit /b 0

:manual
echo Pushed. Now run the %WF% workflow on %CTRL_REPO% from its Actions tab.
exit /b 0

:markers
echo Conflict markers remain. Fix them and run this script again.
exit /b 1

:fail
echo Failed.
exit /b 1
