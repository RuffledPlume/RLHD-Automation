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
  if (-not (Test-Git rev-parse -q --verify MERGE_HEAD)) {
    if (Test-Git rev-parse -q --verify "refs/heads/fix/$Key") {
      Write-Host "fix/$Key already exists, continuing on it"
      Invoke-Git checkout "fix/$Key"
    } else {
      Invoke-Git fetch origin
      if ($Remote -ne 'origin') {
        if (-not (Test-Git remote get-url $Remote)) { Invoke-Git remote add $Remote $Url }
        Invoke-Git fetch $Remote "+refs/heads/${Branch}:refs/remotes/$Remote/$Branch"
      }
      Invoke-Git checkout -b "fix/$Key" "origin/conflicts/$Key"
      & git merge --no-ff $Ref        # conflicts are expected here
      if ($MergeTool) { & git -c mergetool.keepBackup=false mergetool }
    }
  }

  if (Test-Git rev-parse -q --verify MERGE_HEAD) {
    Write-Host ''
    Write-Host 'Conflicted files:'
    & git diff --name-only --diff-filter=U
    Write-Host ''
    Read-Host 'Resolve them (mergetool, IDE or editor), save, then press Enter' | Out-Null

    & git grep -nE '^(<<<<<<<|>>>>>>>) ' -- .
    if ($LASTEXITCODE -eq 0) {
      throw 'Conflict markers remain. Fix them and run the command again.'
    }
    Invoke-Git add -u
    & git -c core.editor=true merge --continue
    if ($LASTEXITCODE -ne 0) { throw 'git merge --continue failed' }
  }

  Invoke-Git push origin "HEAD:conflicts/$Key"

  $triggered = $false
  if (Get-Command gh -ErrorAction SilentlyContinue) {
    & gh workflow run $WorkflowFile --repo $CtrlRepo --ref $WorkflowBranch
    $triggered = ($LASTEXITCODE -eq 0)
  }
  if ($triggered) {
    Write-Host 'Workflow triggered.'
  } else {
    Write-Host "Pushed. Now run the '$WorkflowFile' workflow on $CtrlRepo from its Actions tab."
  }
} catch {
  Write-Host $_.Exception.Message -ForegroundColor Red
  exit 1
}
