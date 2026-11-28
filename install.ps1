#Requires -Version 5.1
#
# NOTE: keep this file pure ASCII.
# Windows PowerShell 5.1 decodes a BOM-less script using the ANSI codepage, so
# non-ASCII text can swallow a closing quote and break parsing. A UTF-8 BOM
# would also work, but any tool that rewrites the file may drop it, so ASCII is
# the durable answer for an installer that has to run everywhere.
<#
.SYNOPSIS
    Bootstrap this dotfiles repository as the Neovim configuration.

.DESCRIPTION
    Links <repo>\nvim into the Neovim config directory, backing up whatever was
    already there, then restores plugins from lazy-lock.json.

    The config directory is resolved from the environment, never hard-coded:
      Windows : %LOCALAPPDATA%\nvim
      Linux   : $XDG_CONFIG_HOME/nvim   (default ~/.config/nvim)
      macOS   : $XDG_CONFIG_HOME/nvim   (default ~/.config/nvim)

    Windows uses a directory junction, so no Administrator rights are needed.

.PARAMETER DryRun
    Print what would happen and change nothing.

.PARAMETER NoPlugins
    Skip the headless "Lazy restore" plugin installation.

.PARAMETER NoDeps
    Skip installing the external programs the config calls (ripgrep, fd,
    pandoc, mermaid-cli, lazygit).

.PARAMETER Update
    Run "git pull --ff-only" before linking. Handy on a second machine.

.PARAMETER Target
    Override the Neovim config directory (mainly for testing).

.PARAMETER EmacsTarget
    Override the Emacs config directory (mainly for testing).

.PARAMETER DshHome
    Override the DeepSeek Harness home (default: $env:DSH_HOME, else ~\.dsh).
    Mainly for testing against an isolated home.

.PARAMETER NoDsh
    Skip the dsh section entirely (links, generated AGENTS.md, plugin install).

.PARAMETER DshNoInstall
    Link the dsh config but skip "dsh plugin --profile desktop install".

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install.ps1

.EXAMPLE
    .\install.ps1 -DryRun

.EXAMPLE
    .\install.ps1 -Update
#>
[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$NoPlugins,
    [switch]$NoDeps,
    [switch]$Update,
    [string]$Target,
    [string]$EmacsTarget,
    [string]$DshHome,
    [switch]$NoDsh,
    [switch]$DshNoInstall
)

$ErrorActionPreference = 'Stop'

function Write-Step { param([string]$Message) Write-Host "==> $Message" -ForegroundColor Cyan }
function Write-Info { param([string]$Message) Write-Host "    $Message" }
function Write-Ok { param([string]$Message) Write-Host "  ok  $Message" -ForegroundColor Green }
function Write-Warn { param([string]$Message) Write-Host "  !   $Message" -ForegroundColor Yellow }

# --- locate the repository ---------------------------------------------------

if ($PSScriptRoot) {
    $repoRoot = $PSScriptRoot
} else {
    $repoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
}

$sourceNvim = Join-Path $repoRoot 'nvim'
if (-not (Test-Path -LiteralPath (Join-Path $sourceNvim 'init.lua'))) {
    throw 'Could not find nvim/init.lua next to this script. Run install.ps1 from the root of the dotfiles repository.'
}

$sourceEmacs = Join-Path $repoRoot 'emacs'
if (-not (Test-Path -LiteralPath (Join-Path $sourceEmacs 'init.el'))) {
    throw 'Could not find emacs/init.el next to this script. Run install.ps1 from the root of the dotfiles repository.'
}

$onWindows = ($env:OS -eq 'Windows_NT')

# --- locate the dsh configuration and resolve its home -----------------------

$sourceDsh = Join-Path $repoRoot 'dsh'
if (-not (Test-Path -LiteralPath (Join-Path $sourceDsh 'cordis.patch.yml'))) {
    if (-not $NoDsh) {
        throw 'Could not find dsh/cordis.patch.yml next to this script. Run install.ps1 from the root of the dotfiles repository.'
    }
}

if ($DshHome) {
    $dshHome = [System.IO.Path]::GetFullPath($DshHome)
} elseif (-not [string]::IsNullOrWhiteSpace($env:DSH_HOME)) {
    $dshHome = [System.IO.Path]::GetFullPath($env:DSH_HOME)
} else {
    $dshHome = [System.IO.Path]::GetFullPath((Join-Path $HOME '.dsh'))
}
if (-not $NoDsh) {
    $homeFull = [System.IO.Path]::GetFullPath($HOME)
    if ($dshHome -eq $homeFull) {
        throw 'refusing to use HOME itself as the dsh home; pass -DshHome explicitly'
    }
}

# --- resolve the Neovim config directory from the environment ----------------

if (-not $Target) {
    if ($onWindows) {
        if ([string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
            throw '$env:LOCALAPPDATA is not set; pass -Target explicitly.'
        }
        $Target = Join-Path $env:LOCALAPPDATA 'nvim'
    } else {
        $base = $env:XDG_CONFIG_HOME
        if ([string]::IsNullOrWhiteSpace($base)) { $base = Join-Path $HOME '.config' }
        $Target = Join-Path $base 'nvim'
    }
}
$Target = [System.IO.Path]::GetFullPath($Target)

# On Windows the Emacs config directory depends on the environment that
# launches Emacs:
#   HOME set   -> $HOME\.emacs.d        (inherited from Git Bash and friends)
#   HOME unset -> %APPDATA%\.emacs.d    (Start menu / Explorer launch)
# Emacs itself sets HOME to %APPDATA% when it is missing, so both can apply.
# Rather than guessing how Emacs will be started, link both to this repo.
if ($EmacsTarget) {
    $emacsTargets = @([System.IO.Path]::GetFullPath($EmacsTarget))
} else {
    $candidates = @()
    if (-not [string]::IsNullOrWhiteSpace($env:APPDATA)) {
        $candidates += (Join-Path $env:APPDATA '.emacs.d')
    }
    $candidates += (Join-Path $HOME '.emacs.d')
    $emacsTargets = @($candidates |
        ForEach-Object { [System.IO.Path]::GetFullPath($_) } |
        Select-Object -Unique)
}

# --- helpers -----------------------------------------------------------------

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

# --- banner ------------------------------------------------------------------

Write-Step "dotfiles : $repoRoot"
Write-Step "nvim dir : $Target"
foreach ($t in $emacsTargets) { Write-Step "emacs dir: $t" }
if ($NoDsh) { Write-Info 'dsh      : skipped (-NoDsh)' }
else { Write-Step "dsh home : $dshHome" }
if ($DryRun) { Write-Warn 'dry run: nothing will be changed' }

# --- optional git pull -------------------------------------------------------

if ($Update) {
    if (Test-Path -LiteralPath (Join-Path $repoRoot '.git')) {
        if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
            Write-Warn 'git is not on PATH; -Update ignored'
        } else {
            Write-Step 'git pull --ff-only'
            if ($DryRun) {
                Write-Info 'skipped (dry run)'
            } else {
                # nvim/ is the live config dir and lazy.nvim rewrites
                # lazy-lock.json in place. Any local drift makes the worktree
                # dirty and git pull --ff-only refuses it. The repo's lock wins,
                # so drop local drift before pulling.
                & git -C $repoRoot checkout -- nvim/lazy-lock.json 2>$null | Out-Null
                & git -C $repoRoot pull --ff-only
                if ($LASTEXITCODE -ne 0) { throw 'git pull failed; run `git -C <repo> status` and retry.' }
                Write-Ok 'repository up to date'
            }
        }
    } else {
        Write-Warn 'not a git checkout; -Update ignored'
    }
}

# --- external dependencies ---------------------------------------------------
#
# The config shells out to these programs: without them nvim's pickers and
# Emacs previews fall over. A command that already exists is skipped WITHOUT a
# version check -- the warning says so, because "found" does not mean "new
# enough". -NoDeps turns the whole step off.

function Test-Command {
    param([string]$Name)
    return ($null -ne (Get-Command $Name -ErrorAction SilentlyContinue))
}

function Get-ToolVersion {
    param([string]$Name)
    try {
        switch ($Name) {
            'rg'     { return ((& rg --version 2>$null | Select-Object -First 1)) }
            'fd'     { return ((& fd --version 2>$null | Select-Object -First 1)) }
            'pandoc' { return ((& pandoc --version 2>$null | Select-Object -First 1)) }
            'mmdc'   { return ((& mmdc --version 2>$null | Select-Object -First 1)) }
            'lazygit' {
                $line = (& lazygit --version 2>$null)
                $part = ($line -split ', ') | Where-Object { $_ -match '^version=' } | Select-Object -First 1
                if ($part) { return ($part -replace '^version=', '') }
            }
        }
    } catch { }
    return $null
}

function Install-WingetPackage {
    param([string]$Id)
    & winget install --id $Id -e --silent --accept-package-agreements --accept-source-agreements | Out-Null
    return ($LASTEXITCODE -eq 0)
}

$depList = @(
    @{ Cmd = 'rg';      Package = 'BurntSushi.ripgrep.MSVC'; Npm = $null },
    @{ Cmd = 'fd';      Package = 'sharkdp.fd';              Npm = $null },
    @{ Cmd = 'pandoc';  Package = 'JohnMacFarlane.Pandoc';   Npm = $null },
    @{ Cmd = 'lazygit'; Package = 'JesseDuffield.lazygit';   Npm = $null },
    @{ Cmd = 'mmdc';    Package = $null;                     Npm = '@mermaid-js/mermaid-cli' }
)

if ($NoDeps) {
    Write-Info 'skipping external dependencies (-NoDeps)'
} else {
    Write-Step 'external dependencies'
    $hasWinget = Test-Command 'winget'
    if (-not $hasWinget) {
        Write-Warn 'winget is not available; install these manually: ripgrep fd pandoc mermaid-cli lazygit'
    } else {
        foreach ($dep in $depList) {
            $cmd = [string]$dep.Cmd
            if (Test-Command $cmd) {
                $ver = Get-ToolVersion $cmd
                if ([string]::IsNullOrWhiteSpace($ver)) {
                    Write-Warn "$cmd present -- skipped, version is not checked"
                } else {
                    Write-Warn "$cmd present ($ver) -- skipped, version is not checked"
                }
                continue
            }
            if ($dep.Package) {
                if ($DryRun) {
                    Write-Info "would install $cmd via winget ($($dep.Package))"
                } elseif (Install-WingetPackage $dep.Package) {
                    Write-Ok "$cmd installed ($($dep.Package))"
                } else {
                    Write-Warn "$cmd installation failed -- install it manually"
                }
            } elseif ($dep.Npm -and (Test-Command 'npm')) {
                if ($DryRun) {
                    Write-Info "would install $cmd via npm ($($dep.Npm))"
                } else {
                    Write-Info "installing $cmd via npm ($($dep.Npm))"
                    & npm install -g $dep.Npm | Out-Null
                    if ($LASTEXITCODE -eq 0) { Write-Ok "$cmd installed (npm: $($dep.Npm))" }
                    else { Write-Warn "$cmd installation failed -- install it manually" }
                }
            } else {
                Write-Warn "$cmd not found and no installer is available -- install it manually"
            }
        }
    }
}

# --- link a config directory into place --------------------------------------

function Install-Link {
    param(
        [string]$Source,
        [string]$Target,
        [string]$Label
    )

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
            # A link holds no content of its own, so backing it up is pointless
            # and can fail when its target is gone. Just remove it:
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

Install-Link -Source $sourceNvim -Target $Target -Label 'nvim'
foreach ($t in $emacsTargets) {
    Install-Link -Source $sourceEmacs -Target $t -Label 'emacs'
}

# --- dsh ---------------------------------------------------------------------
#
# Only the *configuration* is versioned. Everything mutable under the dsh home
# (sessions, attachments, cache, storages, dsh-runtimes, .credentials.yaml,
# profile node_modules) stays local. The profile directories are junctioned
# whole because the settings pages rewrite cordis.patch.yml with an atomic
# rename, which would replace a file symlink instead of writing through it.

function Install-FileLink {
    param(
        [string]$Source,
        [string]$Target,
        [string]$Label
    )

    $existing = Get-Item -LiteralPath $Target -Force -ErrorAction SilentlyContinue
    $linkTarget = Get-LinkTarget $existing
    $alreadyLinked = ($null -ne $linkTarget) -and
                     ((Resolve-RealPath $linkTarget) -eq (Resolve-RealPath $Source))

    if ($alreadyLinked) {
        Write-Ok "$Label already links to $Source"
        return
    }

    # Copy mode: an identical regular file still deserves one upgrade attempt to
    # a real symlink, but it must not be backed up again (it is identical).
    $sameContent = $false
    if ($null -ne $existing -and -not $existing.LinkType -and
        (Test-Path -LiteralPath $Target -PathType Leaf)) {
        $targetText = Get-Content -Raw -LiteralPath $Target -ErrorAction SilentlyContinue
        $sourceText = Get-Content -Raw -LiteralPath $Source -ErrorAction SilentlyContinue
        if ($null -ne $targetText -and $targetText -eq $sourceText) { $sameContent = $true }
    }

    if ($null -ne $existing -and -not $sameContent) {
        if ($existing.LinkType) {
            if ($DryRun) {
                Write-Info "would remove stale $Label $Target"
            } else {
                Remove-Item -LiteralPath $Target -Force -ErrorAction Stop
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
    } elseif ($sameContent -and -not $DryRun) {
        Remove-Item -LiteralPath $Target -Force -ErrorAction Stop
    }

    $parent = Split-Path -Parent $Target
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        if (-not $DryRun) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    }

    if ($DryRun) {
        Write-Info "would create file symlink $Target -> $Source"
        return
    }

    $linked = $false
    try {
        New-Item -ItemType SymbolicLink -Path $Target -Target $Source -ErrorAction Stop | Out-Null
        $linked = $true
    } catch {
        # PowerShell 5.1's New-Item does not pass SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE,
        # so it fails even with Developer Mode on. Node's libuv does pass it; use it
        # as a better fallback before degrading to a copy.
        $nodeCmd = Get-Command node -ErrorAction SilentlyContinue
        if ($null -ne $nodeCmd) {
            $env:DSH_LINK_SOURCE = $Source
            $env:DSH_LINK_TARGET = $Target
            # Native stderr becomes an error record; under $ErrorActionPreference
            # = 'Stop' that would abort the installer instead of falling back.
            $previousEap = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            & $nodeCmd.Source -e "require('fs').symlinkSync(process.env.DSH_LINK_SOURCE, process.env.DSH_LINK_TARGET, 'file')" 2>&1 | Out-Null
            $nodeExit = $LASTEXITCODE
            $ErrorActionPreference = $previousEap
            Remove-Item Env:\DSH_LINK_SOURCE, Env:\DSH_LINK_TARGET -ErrorAction SilentlyContinue
            if ($nodeExit -eq 0) { $linked = $true }
        }
    }

    if ($linked) {
        Write-Ok "file symlink created: $Target -> $Source"
    } elseif ($sameContent) {
        Write-Warn "$Label stays a copy (symlink creation unavailable here)"
        Write-Warn "  editing the repo will not update it until you re-run the installer"
        Copy-Item -LiteralPath $Source -Destination $Target -Force
    } else {
        # A copy keeps the config working, but it is not tracked: say so loudly.
        Copy-Item -LiteralPath $Source -Destination $Target -Force
        Write-Warn 'could not create a symlink here (Developer Mode / node unavailable)'
        Write-Warn "  copied $Source instead; the copy is NOT tracked - re-run the installer after editing it"
    }
}

# AGENTS.md is composed from a shared base plus the platform fragment, because
# the brush/RTK/sandbox facts are OS-specific and would mislead the other machine.
function Write-GeneratedInstructions {
    $fragmentName = if ($onWindows) { 'AGENTS.win32.md' } else { 'AGENTS.linux.md' }
    $sharedPath = Join-Path $sourceDsh 'AGENTS.md'
    $fragmentPath = Join-Path $sourceDsh $fragmentName
    $target = Join-Path $dshHome 'AGENTS.md'

    $header = @(
        '# Generated by the dotfiles installer - do not edit this file.'
        "# Sources: dsh/AGENTS.md + dsh/$fragmentName"
        '# Edit those files in the dotfiles repo and re-run the installer.'
        ''
    ) -join "`n"

    # -Encoding UTF8 matters: Windows PowerShell 5.1 decodes UTF-8 without it as
    # ANSI, which turns every non-ASCII character in this repo into mojibake.
    $shared = (Get-Content -Raw -LiteralPath $sharedPath -Encoding UTF8).TrimEnd()
    $fragment = (Get-Content -Raw -LiteralPath $fragmentPath -Encoding UTF8).TrimEnd()
    $text = $header + "`n" + $shared + "`n`n" + $fragment + "`n"

    $existing = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
    if ($null -ne $existing -and -not $existing.LinkType) {
        $current = Get-Content -Raw -LiteralPath $target -Encoding UTF8 -ErrorAction SilentlyContinue
        if ($current -eq $text) {
            Write-Ok 'AGENTS.md already up to date'
            return
        }
    }

    if ($DryRun) {
        Write-Info "would generate $target from dsh/AGENTS.md + dsh/$fragmentName"
        return
    }

    if ($null -ne $existing -and $existing.LinkType) {
        Remove-Item -LiteralPath $target -Force -ErrorAction Stop
        Write-Info "replaced the old AGENTS.md link at $target"
    }
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($target, $text, $encoding)
    Write-Ok "AGENTS.md generated from dsh/AGENTS.md + dsh/$fragmentName"
}

if ($NoDsh) {
    Write-Info 'skipping dsh configuration (-NoDsh)'
} else {
    Write-Step 'dsh configuration'

    if (-not (Test-Path -LiteralPath $dshHome)) {
        if ($DryRun) {
            Write-Info "would create $dshHome"
        } else {
            New-Item -ItemType Directory -Path $dshHome -Force | Out-Null
            Write-Ok "created $dshHome"
        }
    }

    Install-FileLink -Source (Join-Path $sourceDsh 'cordis.patch.yml') `
                     -Target (Join-Path $dshHome 'cordis.patch.yml') `
                     -Label 'dsh home patch'
    Write-GeneratedInstructions
    # Keep the downloaded per-platform skill launcher binary (20 MB, ignored by
    # git) instead of forcing a re-download after the skills directory links.
    $liveSkillBin = Join-Path $dshHome 'skills/impeccable/scripts/bin'
    $repoSkillBin = Join-Path $sourceDsh 'skills/impeccable/scripts/bin'
    $liveSkillsItem = Get-Item -LiteralPath (Join-Path $dshHome 'skills') -Force -ErrorAction SilentlyContinue
    $liveSkillsIsLink = ($null -ne $liveSkillsItem) -and $liveSkillsItem.LinkType
    if (-not $liveSkillsIsLink -and (Test-Path -LiteralPath $liveSkillBin -PathType Container) -and
        -not (Test-Path -LiteralPath $repoSkillBin)) {
        if ($DryRun) {
            Write-Info 'would keep the downloaded impeccable launcher binary'
        } else {
            Move-Item -LiteralPath $liveSkillBin -Destination $repoSkillBin
            Write-Ok 'kept the downloaded impeccable launcher binary'
        }
    }
    Install-Link -Source (Join-Path $sourceDsh 'skills') `
                 -Target (Join-Path $dshHome 'skills') -Label 'dsh skills'

    $profilesDir = Join-Path $dshHome 'profiles'
    if (-not (Test-Path -LiteralPath $profilesDir)) {
        if (-not $DryRun) { New-Item -ItemType Directory -Path $profilesDir -Force | Out-Null }
    }
    foreach ($profileName in @('desktop', 'web', 'acp', 'headless')) {
        $liveProfile = Join-Path $profilesDir $profileName
        $repoProfile = Join-Path $sourceDsh "profiles/$profileName"
        # The profile directory becomes the repo directory, so installed packages
        # must move with it; otherwise linking would hide node_modules and the
        # app would need a fresh "dsh plugin install" (or fail offline).
        $liveModules = Join-Path $liveProfile 'node_modules'
        $repoModules = Join-Path $repoProfile 'node_modules'
        $liveIsLink = $false
        $liveItem = Get-Item -LiteralPath $liveProfile -Force -ErrorAction SilentlyContinue
        if ($null -ne $liveItem -and $liveItem.LinkType) { $liveIsLink = $true }
        if (-not $liveIsLink -and (Test-Path -LiteralPath $liveModules -PathType Container) -and
            -not (Test-Path -LiteralPath $repoModules)) {
            if ($DryRun) {
                Write-Info "would move installed $profileName node_modules into the repo profile"
            } else {
                Move-Item -LiteralPath $liveModules -Destination $repoModules
                Write-Ok "moved installed $profileName node_modules into the repo profile"
            }
        }
        try {
            Install-Link -Source $repoProfile `
                         -Target $liveProfile `
                         -Label "dsh profile $profileName"
        } catch {
            # A running DSH keeps an HMR watcher on the profile directory, so
            # Windows refuses the rename. Put node_modules back and leave the
            # live profile untouched; the home layer already carries the policy.
            if ((Test-Path -LiteralPath $repoModules -PathType Container) -and
                -not (Test-Path -LiteralPath $liveModules)) {
                Move-Item -LiteralPath $repoModules -Destination $liveModules
                Write-Warn "restored $profileName node_modules"
            }
            Write-Warn "could not replace $liveProfile while it is in use"
            Write-Warn "  close DSH, then re-run the installer to finish linking $profileName"
        }
    }

    if ($onWindows) {
        $nodeModules = Join-Path $profilesDir 'node_modules'
        if (-not (Test-Path -LiteralPath $nodeModules)) {
            if (-not $DryRun) { New-Item -ItemType Directory -Path $nodeModules -Force | Out-Null }
        }
        Install-Link -Source (Join-Path $sourceDsh 'win32/dsh-brush-local') `
                     -Target (Join-Path $nodeModules 'dsh-brush-local') `
                     -Label 'dsh-brush-local'
        if (-not $DryRun -and $null -eq (Get-Command brush -ErrorAction SilentlyContinue)) {
            Write-Warn 'brush is not on PATH; the Windows bash lane fails until it is installed'
        }
    } else {
        Write-Info 'Linux: dsh-brush-local and dsh-ops are Windows-only and stay uninstalled'
    }

    if ($DshNoInstall) {
        Write-Info 'skipping dsh plugin installation (-DshNoInstall)'
    } elseif ($DryRun) {
        if ($onWindows) { Write-Info 'would run: dsh plugin --profile desktop install' }
        else { Write-Info 'would run: dsh plugin --profile web install (no dependencies today)' }
    } elseif (-not $onWindows) {
        Write-Info 'Linux: the web profile has no npm dependencies; nothing to install'
    } elseif (Test-Path -LiteralPath (Join-Path $profilesDir 'desktop\node_modules') -PathType Container) {
        Write-Ok 'desktop profile dependencies already present (node_modules kept)'
    } elseif ($null -eq (Get-Command dsh -ErrorAction SilentlyContinue)) {
        Write-Warn 'dsh is not on PATH; skipping "dsh plugin --profile desktop install"'
    } else {
        $previousDshHome = $env:DSH_HOME
        $env:DSH_HOME = $dshHome
        & dsh plugin --profile desktop install
        $env:DSH_HOME = $previousDshHome
        if ($LASTEXITCODE -ne 0) {
            Write-Warn 'dsh plugin install failed; run it manually: dsh plugin --profile desktop install'
        } else {
            Write-Ok 'desktop profile dependencies installed'
        }
    }
}

# --- plugins -----------------------------------------------------------------

if ($NoPlugins) {
    Write-Info 'skipping plugin installation (-NoPlugins)'
} else {
    $nvimCmd = Get-Command nvim -ErrorAction SilentlyContinue
    if ($null -eq $nvimCmd) {
        Write-Warn 'nvim is not on PATH; skipping plugin installation'
    } elseif ($DryRun) {
        Write-Info 'would run: nvim --headless "+Lazy! restore" +qa'
    } else {
        Write-Step 'installing plugins from lazy-lock.json'
        & $nvimCmd.Source --headless '+Lazy! restore' +qa
        if ($LASTEXITCODE -ne 0) {
            Write-Warn 'Lazy restore failed; trying Lazy sync instead'
            & $nvimCmd.Source --headless '+Lazy! sync' +qa
            if ($LASTEXITCODE -ne 0) { Write-Warn 'plugin installation failed, open nvim and run :Lazy' }
        } else {
            Write-Ok 'plugins restored'
        }
    }
}

# --- lock drift --------------------------------------------------------------

if (-not $DryRun -and -not $NoPlugins -and (Test-Path -LiteralPath (Join-Path $repoRoot '.git'))) {
    $lockDirty = & git -C $repoRoot status --porcelain -- nvim/lazy-lock.json 2>$null
    if ($lockDirty) {
        Write-Warn 'lazy-lock.json still differs from the installed plugins (restore did not fully converge)'
        Write-Info "Treat the repo as the source of truth: git -C `"$repoRoot`" checkout -- nvim/lazy-lock.json"
        Write-Info 'To pin local versions: commit and push; otherwise the next -Update discards that drift'
    }
}

# --- done --------------------------------------------------------------------

Write-Host ''
if ($DryRun) {
    Write-Warn 'dry run complete. Re-run without -DryRun to apply.'
} else {
    if ($onWindows) {
        $dataDir = Join-Path $env:LOCALAPPDATA 'nvim-data'
    } else {
        $base = $env:XDG_DATA_HOME
        if ([string]::IsNullOrWhiteSpace($base)) { $base = Join-Path $HOME '.local/share' }
        $dataDir = Join-Path $base 'nvim'
    }
    Write-Ok 'done. Start nvim and wait for the first-run setup to finish.'
    Write-Info "nvim  : $Target"
    Write-Info "plugins: $dataDir (not versioned)"
    foreach ($t in $emacsTargets) { Write-Info "emacs : $t" }
    if (-not $NoDsh) {
        Write-Info "dsh    : $dshHome"
        if ($onWindows) { Write-Info "dsh profile: desktop (Electron app) - brush lane from the home patch" }
        else { Write-Info "dsh profile: web - bash from the shipped base; API key lives outside the repo" }
    }
    if ($null -ne (Get-Command emacs -ErrorAction SilentlyContinue)) {
        Write-Info 'Emacs does not auto-install: run M-x my/bootstrap-packages once inside it.'
    } else {
        Write-Warn 'emacs is not on PATH; once installed, run M-x my/bootstrap-packages inside it.'
    }
}
