# Shared helpers for the dotfiles installer.
#
# Dot-source this file from install.ps1 and from scripts/ps/*.ps1. It defines
# functions only: no paths, no side effects, no state.
#
# NOTE: keep every .ps1 file pure ASCII. Windows PowerShell 5.1 decodes a
# BOM-less script with the ANSI codepage, so non-ASCII text can break parsing.

function Write-Step { param([string]$Message) Write-Host "==> $Message" -ForegroundColor Cyan }
function Write-Info { param([string]$Message) Write-Host "    $Message" }
function Write-Ok { param([string]$Message) Write-Host "  ok  $Message" -ForegroundColor Green }
function Write-Warn { param([string]$Message) Write-Host "  !   $Message" -ForegroundColor Yellow }

function Test-Command {
    param([string]$Name)
    return ($null -ne (Get-Command $Name -ErrorAction SilentlyContinue))
}

# Normalise a path for comparison: strip the Global\ / \??\ / \\?\ prefix that
# Windows gives reparse points, resolve it, drop trailing separators, fold case.
function Resolve-RealPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    $clean = $Path -replace '^Global\\', '' -replace '^\\\?\?\\', '' -replace '^\\\?\\', ''
    try { $clean = (Resolve-Path -LiteralPath $clean -ErrorAction Stop).ProviderPath } catch { }
    return ([string]$clean).TrimEnd('\', '/').ToLowerInvariant()
}

function Get-LinkTarget {
    param($Item)
    if ($null -eq $Item) { return $null }
    if (-not ($Item.PSObject.Properties.Name -contains 'LinkType')) { return $null }
    if (-not $Item.LinkType) { return $null }
    # @() must wrap the whole pipeline: with a single target the pipeline
    # collapses to a string, and "D:\dir"[0] is the letter 'D', not a path.
    $targets = @($Item.Target | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($targets.Count -eq 0) { return $null }
    # PowerShell 5.1 prefixes a junction's Target with the "Global\" namespace.
    # Without stripping it the path never matches the repo, so the
    # "already linked" check silently fails forever.
    return ([string]$targets[0]) -replace '^Global\\', ''
}

# Backup names must be unique: two runs inside the same second would otherwise
# collide and Move-Item would fail.
function New-BackupName {
    param([string]$Path)
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $name = "$Path.bak-$stamp"
    $n = 0
    while (Test-Path -LiteralPath $name) {
        $n++
        $name = "$Path.bak-$stamp-$n"
    }
    return $name
}

# Link one directory into place: junction on Windows (no admin needed), symlink
# elsewhere. An existing real directory is backed up first; an existing link is
# dropped without a backup because it has no content of its own.
function Install-Link {
    param(
        [string]$Source,
        [string]$Target,
        [string]$Label,
        [switch]$DryRun
    )

    $onWindows = ($env:OS -eq 'Windows_NT')
    $existing = Get-Item -LiteralPath $Target -Force -ErrorAction SilentlyContinue
    $linkTarget = Get-LinkTarget $existing
    $alreadyLinked = ($null -ne $linkTarget) -and
                     ((Resolve-RealPath $linkTarget) -eq (Resolve-RealPath $Source))

    if ($alreadyLinked) {
        Write-Ok "$Label already links to $Source"
        return
    }

    if ($null -ne $existing) {
        if ($existing.LinkType) {
            # Directory.Delete drops the reparse point only.
            if ($DryRun) {
                Write-Info "would remove stale $Label $Target"
            } else {
                try {
                    [System.IO.Directory]::Delete($Target, $false)
                } catch {
                    Remove-Item -LiteralPath $Target -Force -ErrorAction Stop
                }
                Write-Ok "stale $Label removed: $Target"
            }
        } else {
            $backup = New-BackupName $Target
            if ($DryRun) {
                Write-Info "would move existing $Label $Target -> $backup"
            } else {
                Move-Item -LiteralPath $Target -Destination $backup
                Write-Ok "existing $Label backed up to $backup"
            }
        }
    }

    $parent = Split-Path -Parent $Target
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        if ($DryRun) {
            Write-Info "would create $parent"
        } else {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
    }

    if ($DryRun) {
        if ($onWindows) { Write-Info "would create junction $Target -> $Source" }
        else { Write-Info "would create symlink $Target -> $Source" }
        return
    }

    if ($onWindows) {
        New-Item -ItemType Junction -Path $Target -Target $Source | Out-Null
        Write-Ok "junction created: $Target -> $Source"
    } else {
        New-Item -ItemType SymbolicLink -Path $Target -Target $Source | Out-Null
        Write-Ok "symlink created: $Target -> $Source"
    }
}
