# Link the Neovim config and restore plugins from lazy-lock.json.
#
# Called by install.ps1; runnable on its own:
#   .\scripts\ps\nvim.ps1 -Source .\nvim -Target "$env:LOCALAPPDATA\nvim" -DryRun
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Target,
    [Parameter(Mandatory = $true)][string]$RepoRoot,
    [switch]$DryRun,
    [switch]$NoPlugins
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

Install-Link -Source $Source -Target $Target -Label 'nvim' -DryRun:$DryRun

if ($NoPlugins) {
    Write-Info 'skipping plugin installation (-NoPlugins)'
    return
}

$nvimCmd = Get-Command nvim -ErrorAction SilentlyContinue
if ($null -eq $nvimCmd) {
    Write-Warn 'nvim is not on PATH; skipping plugin installation'
    return
}
if ($DryRun) {
    Write-Info 'would run: nvim --headless "+Lazy! restore" +qa'
    return
}

Write-Step 'installing plugins from lazy-lock.json'
& $nvimCmd.Source --headless '+Lazy! restore' +qa
if ($LASTEXITCODE -ne 0) {
    Write-Warn 'Lazy restore failed; trying Lazy sync instead'
    & $nvimCmd.Source --headless '+Lazy! sync' +qa
    if ($LASTEXITCODE -ne 0) { Write-Warn 'plugin installation failed, open nvim and run :Lazy' }
} else {
    Write-Ok 'plugins restored'
}

# lazy.nvim rewrites lazy-lock.json in place, so a successful restore can still
# leave the worktree dirty. The repo's lock is the source of truth.
if (Test-Path -LiteralPath (Join-Path $RepoRoot '.git')) {
    $lockDirty = & git -C $RepoRoot status --porcelain -- nvim/lazy-lock.json 2>$null
    if ($lockDirty) {
        Write-Warn 'lazy-lock.json still differs from the installed plugins (restore did not fully converge)'
        Write-Info "Treat the repo as the source of truth: git -C `"$RepoRoot`" checkout -- nvim/lazy-lock.json"
        Write-Info 'To pin local versions: commit and push; otherwise the next -Update discards that drift'
    }
}
