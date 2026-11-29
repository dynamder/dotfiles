# Link the DeepSeek Harness configuration into its home.
#
# Called by install.ps1; runnable on its own:
#   .\scripts\ps\dsh.ps1 -RepoRoot . -DshHome "$HOME\.dsh" -DryRun
#
# Only configuration is versioned. Everything mutable under the dsh home
# (sessions, attachments, cache, storages, dsh-runtimes, .credentials.yaml,
# profile node_modules) stays local. Profile directories are junctioned whole
# because the settings pages rewrite cordis.patch.yml with an atomic rename,
# which would replace a file symlink instead of writing through it.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$RepoRoot,
    [Parameter(Mandatory = $true)][string]$DshHome,
    [switch]$DryRun,
    [switch]$DshNoInstall
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

$onWindows = ($env:OS -eq 'Windows_NT')
$sourceDsh = Join-Path $RepoRoot 'dsh'

# --- file symlink with copy fallback -----------------------------------------

function Install-FileLink {
    param(
        [string]$Source,
        [string]$Target,
        [string]$Label,
        [switch]$DryRun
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
        Write-Warn '  editing the repo will not update it until you re-run the installer'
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
    param([switch]$DryRun)

    $fragmentName = if ($onWindows) { 'AGENTS.win32.md' } else { 'AGENTS.linux.md' }
    $sharedPath = Join-Path $sourceDsh 'AGENTS.md'
    $fragmentPath = Join-Path $sourceDsh $fragmentName
    $target = Join-Path $DshHome 'AGENTS.md'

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

# --- main --------------------------------------------------------------------

Write-Step 'dsh configuration'

if (-not (Test-Path -LiteralPath $DshHome)) {
    if ($DryRun) {
        Write-Info "would create $DshHome"
    } else {
        New-Item -ItemType Directory -Path $DshHome -Force | Out-Null
        Write-Ok "created $DshHome"
    }
}

Install-FileLink -Source (Join-Path $sourceDsh 'cordis.patch.yml') `
                 -Target (Join-Path $DshHome 'cordis.patch.yml') `
                 -Label 'dsh home patch' -DryRun:$DryRun
Write-GeneratedInstructions -DryRun:$DryRun

# Keep the downloaded per-platform skill launcher binary (20 MB, ignored by git)
# instead of forcing a re-download after the skills directory links.
$liveSkillBin = Join-Path $DshHome 'skills/impeccable/scripts/bin'
$repoSkillBin = Join-Path $sourceDsh 'skills/impeccable/scripts/bin'
$liveSkillsItem = Get-Item -LiteralPath (Join-Path $DshHome 'skills') -Force -ErrorAction SilentlyContinue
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
             -Target (Join-Path $DshHome 'skills') -Label 'dsh skills' -DryRun:$DryRun

$profilesDir = Join-Path $DshHome 'profiles'
if (-not (Test-Path -LiteralPath $profilesDir)) {
    if (-not $DryRun) { New-Item -ItemType Directory -Path $profilesDir -Force | Out-Null }
}
# Link every profile that exists on either side. The repo side is the source of
# truth (desktop/web/acp/headless/tui/dsh-tui), while the live side also holds
# profiles DSH created by itself (rescue, custom names). A live profile with no
# repo copy is left alone and named: the installer must not invent tracked
# configuration. A profile created after this run needs the installer re-run.
$profileNames = @()
$repoProfilesDir = Join-Path $sourceDsh 'profiles'
if (Test-Path -LiteralPath $repoProfilesDir) {
    $profileNames += @(Get-ChildItem -LiteralPath $repoProfilesDir -Directory -Force |
        Where-Object { $_.Name -notlike 'node_modules*' -and $_.Name -notlike '*.bak-*' } |
        Select-Object -ExpandProperty Name)
}
if (Test-Path -LiteralPath $profilesDir) {
    $profileNames += @(Get-ChildItem -LiteralPath $profilesDir -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike 'node_modules*' -and $_.Name -notlike '*.bak-*' } |
        Select-Object -ExpandProperty Name)
}
$profileNames = @($profileNames | Sort-Object -Unique)

foreach ($profileName in $profileNames) {
    $liveProfile = Join-Path $profilesDir $profileName
    $repoProfile = Join-Path $sourceDsh "profiles/$profileName"
    if (-not (Test-Path -LiteralPath $repoProfile -PathType Container)) {
        Write-Warn "live profile '$profileName' has no dsh/profiles/$profileName in the repo"
        Write-Warn "  leaving it unlinked; commit that directory to version it, then re-run"
        continue
    }
    # The profile directory becomes the repo directory, so installed packages
    # and plugin-manager state must move with it; otherwise linking would hide
    # them and the app would need a fresh "dsh plugin install" (or fail offline).
    $liveIsLink = $false
    $liveItem = Get-Item -LiteralPath $liveProfile -Force -ErrorAction SilentlyContinue
    if ($null -ne $liveItem -and $liveItem.LinkType) { $liveIsLink = $true }
    $movedStates = @()
    try {
        if (-not $liveIsLink) {
            foreach ($stateName in @('node_modules', '.plugin-manager')) {
                $liveState = Join-Path $liveProfile $stateName
                $repoState = Join-Path $repoProfile $stateName
                if (-not (Test-Path -LiteralPath $liveState)) { continue }
                $repoHasState = Test-Path -LiteralPath $repoState
                # Earlier installer runs (or the test sandbox) can leave a
                # placeholder node_modules that holds only the brush-local link.
                # Treat that as absent: otherwise the real dependencies stay in
                # the live profile and are hidden by the junction.
                $repoIsPlaceholder = $false
                if ($repoHasState) {
                    $repoItems = @(Get-ChildItem -LiteralPath $repoState -Force -ErrorAction SilentlyContinue)
                    $repoIsPlaceholder = ($repoItems.Count -eq 0) -or
                        ($stateName -eq 'node_modules' -and
                         @($repoItems | Where-Object { $_.Name -ne 'dsh-brush-local' }).Count -eq 0)
                }
                if ($repoHasState -and -not $repoIsPlaceholder) { continue }
                if ($DryRun) {
                    if ($repoIsPlaceholder) {
                        Write-Info "would merge installed $profileName $stateName into the placeholder"
                    } else {
                        Write-Info "would move installed $profileName $stateName into the repo profile"
                    }
                    continue
                }
                if (-not $repoHasState) {
                    Move-Item -LiteralPath $liveState -Destination $repoState
                    $movedStates += [pscustomobject]@{ Name = $stateName; Whole = $true; Items = @() }
                    Write-Ok "moved installed $profileName $stateName into the repo profile"
                    continue
                }
                # Merge the placeholder item by item. NEVER delete it with
                # Remove-Item -Recurse: the placeholder contains the
                # dsh-brush-local junction into the repo, and recursive deletion
                # follows junctions on Windows, wiping the plugin source.
                $mergedItems = @()
                foreach ($child in @(Get-ChildItem -LiteralPath $liveState -Force)) {
                    $dest = Join-Path $repoState $child.Name
                    if (Test-Path -LiteralPath $dest) { continue }
                    Move-Item -LiteralPath $child.FullName -Destination $dest
                    $mergedItems += $child.Name
                }
                $movedStates += [pscustomobject]@{ Name = $stateName; Whole = $false; Items = $mergedItems }
                Write-Ok "merged installed $profileName $stateName into the repo profile"
            }
        }
        Install-Link -Source $repoProfile `
                     -Target $liveProfile `
                     -Label "dsh profile $profileName" -DryRun:$DryRun
    } catch {
        # A running DSH keeps an HMR watcher on the profile directory, so Windows
        # refuses the rename. Put the moved state back and leave the live
        # profile untouched; the home layer already carries the policy.
        foreach ($state in $movedStates) {
            $liveState = Join-Path $liveProfile $state.Name
            $repoState = Join-Path $repoProfile $state.Name
            if ($state.Whole) {
                if ((Test-Path -LiteralPath $repoState) -and -not (Test-Path -LiteralPath $liveState)) {
                    Move-Item -LiteralPath $repoState -Destination $liveState
                    Write-Warn "restored $profileName $($state.Name)"
                }
            } else {
                if (-not (Test-Path -LiteralPath $liveState)) {
                    New-Item -ItemType Directory -Path $liveState -Force | Out-Null
                }
                foreach ($item in $state.Items) {
                    $src = Join-Path $repoState $item
                    if (Test-Path -LiteralPath $src) {
                        Move-Item -LiteralPath $src -Destination (Join-Path $liveState $item)
                    }
                }
                Write-Warn "restored $profileName $($state.Name)"
            }
        }
        Write-Warn "could not replace $liveProfile while it is in use"
        Write-Warn "  close DSH, then re-run the installer to finish linking $profileName"
    }
}

if ($DshNoInstall) {
    Write-Info 'skipping dsh plugin installation (-DshNoInstall)'
} elseif ($DryRun) {
    if ($onWindows) { Write-Info 'would run: dsh plugin --profile desktop install' }
    else { Write-Info 'would run: dsh plugin --profile web install (no dependencies today)' }
} elseif (-not $onWindows) {
    Write-Info 'Linux: the web profile has no npm dependencies; nothing to install'
} elseif (Test-Path -LiteralPath (Join-Path $profilesDir 'desktop\node_modules/.modules.yaml') -PathType Leaf) {
    Write-Ok 'desktop profile dependencies already present (node_modules kept)'
} elseif (-not (Test-Command 'dsh')) {
    Write-Warn 'dsh is not on PATH; skipping "dsh plugin --profile desktop install"'
} else {
    $previousDshHome = $env:DSH_HOME
    $env:DSH_HOME = $DshHome
    & dsh plugin --profile desktop install
    $env:DSH_HOME = $previousDshHome
    if ($LASTEXITCODE -ne 0) {
        Write-Warn 'dsh plugin install failed; run it manually: dsh plugin --profile desktop install'
    } else {
        Write-Ok 'desktop profile dependencies installed'
    }
}

# dsh 0.2.2's runtime router only resolves a linked plugin's bare imports when
# the link sits in the ACTIVE profile's node_modules: linkedProfileRoots() scans
# <home>/profiles/<profile>/node_modules and never the shared profiles root.
# A link at the shared root still let the entry name resolve there, which is why
# the old layout looked healthy and then failed on every nested `import`.
#
# The home patch inserts brush-local for every win32 profile, so every profile
# that can be booted needs its own link; `dsh web`, `dsh tui` and custom profile
# names all read the same home layer. Enumerate the live profiles instead of a
# fixed list so copies created by DSH (rescue, custom names) are covered too.
# A profile created AFTER this run needs the installer re-run, or the home-level
# row fails to import there.
if ($onWindows) {
    $brushSource = Join-Path $sourceDsh 'win32/dsh-brush-local'
    $brushProfiles = @(Get-ChildItem -LiteralPath $profilesDir -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike 'node_modules*' -and $_.Name -notlike '*.bak-*' })
    if ($brushProfiles.Count -eq 0) {
        Write-Warn 'no dsh profile directories found; brush-local is not linked yet'
    }
    foreach ($profileEntry in $brushProfiles) {
        Install-Link -Source $brushSource `
                     -Target (Join-Path $profileEntry.FullName 'node_modules/dsh-brush-local') `
                     -Label "dsh-brush-local ($($profileEntry.Name))" -DryRun:$DryRun
    }
    if (-not $DryRun -and -not (Test-Command 'brush')) {
        Write-Warn 'brush is not on PATH; the Windows bash lane fails until it is installed'
    }
} else {
    Write-Info 'Linux: dsh-brush-local and dsh-ops are Windows-only and stay uninstalled'
}
