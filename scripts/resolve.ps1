<#
Resolve a conflict published by the "Rebuild feature-dev" workflow (Windows).
Not meant to be run directly: the workflow prints the full command, which
downloads this file and passes the parameters below.

  -Key             conflicts/<Key> branch to work from
  -Ref             ref to merge, e.g. origin/OIT or x-owner__repo/branch
  -Remote          remote that Ref lives on (origin for your own fork)
  -Branch          branch name on that remote
  -Url             git URL for Remote if it is not origin (optional)
  -CtrlRepo        owner/repo of the control repo, for triggering the workflow
  -WorkflowFile    workflow file to trigger
  -WorkflowBranch  branch of the control repo to run it on
  -MergeTool       launch `git mergetool` after the merge

Works in Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only:
5.1 can re-encode it when it is downloaded with a ">" redirect.
#>
param(
  [Parameter(Mandatory = $true)][string]$Key,
  [Parameter(Mandatory = $true)][string]$Ref,
  [Parameter(Mandatory = $true)][string]$Remote,
  [Parameter(Mandatory = $true)][string]$Branch,
  [string]$Url = '',
  [Parameter(Mandatory = $true)][string]$CtrlRepo,
  [Parameter(Mandatory = $true)][string]$WorkflowFile,
  [Parameter(Mandatory = $true)][string]$WorkflowBranch,
  [switch]$MergeTool
)

# Native commands do not throw in PowerShell, so exit codes are checked by hand
$ErrorActionPreference = 'Continue'

function Invoke-Git {      # run git, stop on failure
  & git @args
  if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed (exit code $LASTEXITCODE)" }
}

function Test-Git {        # run git quietly, return $true on success
  & git @args 2>&1 | Out-Null
  return ($LASTEXITCODE -eq 0)
}

try {
  # Enable rerere so repeated conflict resolutions can be reused automatically.
  & git config rerere.enabled true 2>&1 | Out-Null
  & git config rerere.autoupdate true 2>&1 | Out-Null

  if (-not (Test-Git rev-parse -q --verify MERGE_HEAD)) {
    if (Test-Git rev-parse -q --verify "refs/heads/fix/$Key") {
      Write-Host "fix/$Key already exists, continuing on it"
      Invoke-Git checkout "fix/$Key"
      if (-not (Test-Git rev-parse -q --verify MERGE_HEAD) -and -not (Test-Git merge-base --is-ancestor $Ref HEAD)) {
        throw "fix/$Key exists but $Ref is not merged and no merge is in progress. Delete the branch and run again: git branch -D fix/$Key"
      }
    } else {
      $dirty = (& git status --porcelain --untracked-files=no)
      if ($LASTEXITCODE -eq 0 -and $dirty) {
        throw 'Working tree has local changes. Commit or stash them before running this script.'
      }
      Invoke-Git fetch origin
      if ($Remote -ne 'origin') {
        if (-not (Test-Git remote get-url $Remote)) { Invoke-Git remote add $Remote $Url }
        Invoke-Git fetch $Remote "+refs/heads/${Branch}:refs/remotes/$Remote/$Branch"
      }
      Invoke-Git checkout -b "fix/$Key" "origin/conflicts/$Key"
      & git merge --no-ff $Ref        # conflicts are expected here
      $mergeFailed = ($LASTEXITCODE -ne 0)
      # Pick up any rerere auto-resolutions before falling back to manual tools.
      & git rerere 2>&1 | Out-Null
      $remaining = @(& git diff --name-only --diff-filter=U | Where-Object { $_ })
      if ($MergeTool -and $remaining.Count -gt 0) { & git -c mergetool.keepBackup=false mergetool }
      if ($mergeFailed -and -not (Test-Git rev-parse -q --verify MERGE_HEAD)) {
        throw 'Merge failed (no conflict state to resolve). Fix the issue above and run again.'
      }
    }
  }

  if (Test-Git rev-parse -q --verify MERGE_HEAD) {
    # Pick up any rerere auto-resolutions.
    & git rerere 2>&1 | Out-Null

    $conflicts = @(& git diff --name-only --diff-filter=U | Where-Object { $_ })
    if ($conflicts.Count -eq 0) {
      Write-Host 'No unresolved conflicts remain; continuing merge.'
    } else {
      Write-Host ''
      Write-Host 'Conflicted files:'
      $conflicts | ForEach-Object { Write-Host $_ }
      Write-Host ''
      Read-Host 'Resolve them (mergetool, IDE or editor), save, then press Enter' | Out-Null

      # Pick up resolutions made while paused (including rerere recordings).
      & git rerere 2>&1 | Out-Null
      & git grep -nE '^(<<<<<<<|>>>>>>>) ' -- .
      if ($LASTEXITCODE -eq 0) {
        throw 'Conflict markers remain. Fix them and run the command again.'
      }
      $conflicts = @(& git diff --name-only --diff-filter=U | Where-Object { $_ })
      if ($conflicts.Count -gt 0) {
        $conflicts | ForEach-Object { Write-Host $_ }
        throw 'Unresolved conflicts remain. Fix them and run the command again.'
      }
    }
    Invoke-Git add -u
    & git -c core.editor=true merge --continue
    if ($LASTEXITCODE -ne 0) { throw 'git merge --continue failed' }
  }

  Invoke-Git push origin "HEAD:conflicts/$Key"

  function Remove-LocalFix {
    $cur = (& git branch --show-current 2>$null)
    if ($LASTEXITCODE -eq 0 -and $cur -eq "fix/$Key") {
      & git checkout -q --detach HEAD 2>$null | Out-Null
    }
    & git show-ref --verify --quiet "refs/heads/fix/$Key" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
      & git branch -D "fix/$Key" 2>$null | Out-Null
      if ($LASTEXITCODE -eq 0) { Write-Host "Deleted local fix/$Key" }
    }
    & git fetch -p origin 2>$null | Out-Null
  }

  $triggered = $false
  if (Get-Command gh -ErrorAction SilentlyContinue) {
    $prevRun = (& gh run list --workflow $WorkflowFile --repo $CtrlRepo --branch $WorkflowBranch --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId // empty' 2>$null)
    & gh workflow run $WorkflowFile --repo $CtrlRepo --ref $WorkflowBranch
    $triggered = ($LASTEXITCODE -eq 0)
    if ($triggered) {
      Write-Host 'Workflow triggered.'
      $runId = ''
      for ($i = 0; $i -lt 15; $i++) {
        Start-Sleep -Seconds 2
        $runId = (& gh run list --workflow $WorkflowFile --repo $CtrlRepo --branch $WorkflowBranch --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId // empty' 2>$null)
        if ($runId -and $runId -ne $prevRun) { break }
        $runId = ''
      }
      if ($runId) {
        Write-Host "Waiting for workflow run $runId..."
        & gh run watch $runId --repo $CtrlRepo --exit-status
        if ($LASTEXITCODE -eq 0) {
          Write-Host 'Workflow succeeded.'
          Remove-LocalFix
        } else {
          throw "Workflow failed. Leaving local fix/$Key in place. Inspect: gh run view $runId --repo $CtrlRepo --log-failed"
        }
      } else {
        Write-Host "Could not determine workflow run ID; leaving local fix/$Key in place."
      }
    }
  }
  if (-not $triggered) {
    Write-Host "Pushed. Now run the '$WorkflowFile' workflow on $CtrlRepo from its Actions tab."
  }
} catch {
  Write-Host $_.Exception.Message -ForegroundColor Red
  exit 1
}
