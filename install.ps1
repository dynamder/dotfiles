#Requires -Version 5.1
#
# NOTE: keep this file pure ASCII.
# Windows PowerShell 5.1 decodes a BOM-less script using the ANSI codepage, so
# non-ASCII text can swallow a closing quote and break parsing. A UTF-8 BOM
# would also work, but any tool that rewrites the file may drop it, so ASCII is
# the durable answer for an installer that has to run everywhere.
<#
.SYNOPSIS
    Bootstrap this dotfiles repository: Neovim, Emacs, DeepSeek Harness, leaf, zellij, Alacritty and WezTerm.

.DESCRIPTION
    Thin orchestrator. Each step is its own script under scripts\ps\ and can be
    run on its own (they all accept -DryRun):

      deps.ps1   install the external programs the config calls
      nvim.ps1   link nvim\ and restore plugins from lazy-lock.json
      emacs.ps1  link emacs\ into one or more config directories
      dsh.ps1    link dsh\ configuration into the DeepSeek Harness home
      leaf.ps1   link leaf\ (config.toml + themes\) into the leaf config dir
      zellij.ps1 link zellij\ (config.kdl + themes\ + layouts\) into zellij's config dir
      alacritty.ps1 link alacritty\ (alacritty.toml + themes\) into Alacritty's config dir
      wezterm.ps1 link wezterm\ into WezTerm's config dir

    Config directories are resolved from the environment, never hard-coded:
      nvim   Windows: %LOCALAPPDATA%\nvim
             else:    $XDG_CONFIG_HOME/nvim (default ~/.config/nvim)
      emacs  Windows: %APPDATA%\.doom.d, ~\.doom.d AND ~\.config\doom (all three, see README)
             else:    $XDG_CONFIG_HOME/doom (default ~/.config/doom)
      dsh    $env:DSH_HOME, else ~\.dsh
      leaf   Windows: %APPDATA%\leaf
             else:    $XDG_CONFIG_HOME/leaf (default ~/.config/leaf)
      zellij Windows: %APPDATA%\Zellij\config
             else:    $XDG_CONFIG_HOME/zellij (default ~/.config/zellij)
      alacritty Windows: %APPDATA%\alacritty
             else:    $XDG_CONFIG_HOME/alacritty (default ~/.config/alacritty)
      wezterm Windows: %USERPROFILE%\.config\wezterm
             else:    $XDG_CONFIG_HOME/wezterm (default ~/.config/wezterm)

    Windows uses directory junctions, so no Administrator rights are needed.

.PARAMETER DryRun
    Print what would happen and change nothing.

.PARAMETER NoPlugins
    Skip the headless "Lazy restore" plugin installation.

.PARAMETER NoDeps
    Skip installing the external programs the config calls.

.PARAMETER Update
    Run "git pull --ff-only" before linking. Handy on a second machine.

.PARAMETER Target
    Override the Neovim config directory (mainly for testing).

.PARAMETER EmacsTarget
    Override the Emacs config directory (mainly for testing).

.PARAMETER LeafTarget
    Override the leaf config directory (mainly for testing).

.PARAMETER NoLeaf
    Skip the leaf step entirely (link only).

.PARAMETER ZellijTarget
    Override the zellij config directory (mainly for testing).

.PARAMETER NoZellij
    Skip the zellij step entirely (link only).

.PARAMETER AlacrittyTarget
    Override the Alacritty config directory (mainly for testing).

.PARAMETER NoAlacritty
    Skip the Alacritty step entirely (link only).

.PARAMETER WezTermTarget
    Override the WezTerm config directory (mainly for testing).

.PARAMETER NoWezTerm
    Skip the WezTerm step entirely (link only).

.PARAMETER DshHome
    Override the DeepSeek Harness home (default: $env:DSH_HOME, else ~\.dsh).
    Mainly for testing against an isolated home.

.PARAMETER NoDsh
    Skip the dsh step entirely (links, generated AGENTS.md, plugin install).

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
    [string]$LeafTarget,
    [string]$ZellijTarget,
    [string]$AlacrittyTarget,
    [string]$WezTermTarget,
    [string]$DshHome,
    [switch]$NoLeaf,
    [switch]$NoZellij,
    [switch]$NoAlacritty,
    [switch]$NoWezTerm,
    [switch]$NoDsh,
    [switch]$DshNoInstall
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'scripts/ps/common.ps1')

$onWindows = ($env:OS -eq 'Windows_NT')
$stepsDir = Join-Path $PSScriptRoot 'scripts/ps'

# --- locate and validate the sources ----------------------------------------

$sourceNvim = Join-Path $PSScriptRoot 'nvim'
if (-not (Test-Path -LiteralPath (Join-Path $sourceNvim 'init.lua'))) {
    throw 'Could not find nvim/init.lua next to this script. Run install.ps1 from the root of the dotfiles repository.'
}
$sourceEmacs = Join-Path $PSScriptRoot 'emacs'
if (-not (Test-Path -LiteralPath (Join-Path $sourceEmacs 'init.el'))) {
    throw 'Could not find emacs/init.el next to this script. Run install.ps1 from the root of the dotfiles repository.'
}
if (-not $NoDsh -and -not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'dsh/cordis.patch.yml'))) {
    throw 'Could not find dsh/cordis.patch.yml next to this script. Run install.ps1 from the root of the dotfiles repository.'
}
$sourceLeaf = Join-Path $PSScriptRoot 'leaf'
if (-not $NoLeaf -and -not (Test-Path -LiteralPath (Join-Path $sourceLeaf 'config.toml'))) {
    throw 'Could not find leaf/config.toml next to this script. Run install.ps1 from the root of the dotfiles repository.'
}
$sourceZellij = Join-Path $PSScriptRoot 'zellij'
if (-not $NoZellij -and -not (Test-Path -LiteralPath (Join-Path $sourceZellij 'config.kdl'))) {
    throw 'Could not find zellij/config.kdl next to this script. Run install.ps1 from the root of the dotfiles repository.'
}
$sourceAlacritty = Join-Path $PSScriptRoot 'alacritty'
if (-not $NoAlacritty -and -not (Test-Path -LiteralPath (Join-Path $sourceAlacritty 'alacritty.toml'))) {
    throw 'Could not find alacritty/alacritty.toml next to this script. Run install.ps1 from the root of the dotfiles repository.'
}
$sourceWezTerm = Join-Path $PSScriptRoot 'wezterm'
if (-not $NoWezTerm -and -not (Test-Path -LiteralPath (Join-Path $sourceWezTerm 'wezterm.lua'))) {
    throw 'Could not find wezterm/wezterm.lua next to this script. Run install.ps1 from the root of the dotfiles repository.'
}

# --- resolve the target directories from the environment ---------------------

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

# Doom resolves $DOOMDIR differently depending on the environment: ~/.config/doom
# when HOME is inherited, %APPDATA%\.doom.d when Emacs has to invent HOME. On top
# of that, `doom sync` bakes whichever of those was current into the generated
# profile init (`.local/etc/@/init.NN.el`) using the literal `~/.doom.d` spelling,
# so a later start under the other HOME state can miss the config entirely. Link
# all three spellings to the same repo.
if ($EmacsTarget) {
    $emacsTargets = @([System.IO.Path]::GetFullPath($EmacsTarget))
} else {
    $candidates = @()
    if (-not [string]::IsNullOrWhiteSpace($env:APPDATA)) {
        $candidates += (Join-Path $env:APPDATA '.doom.d')
    }
    $candidates += (Join-Path $HOME '.doom.d')
    $configBase = $env:XDG_CONFIG_HOME
    if ([string]::IsNullOrWhiteSpace($configBase)) { $configBase = Join-Path $HOME '.config' }
    $candidates += (Join-Path $configBase 'doom')
    $emacsTargets = @($candidates |
        ForEach-Object { [System.IO.Path]::GetFullPath($_) } |
        Select-Object -Unique)
}

# leaf resolves its own config directory, so the target has to match exactly
# where it looks: %APPDATA%\leaf on Windows, XDG otherwise.
if ($LeafTarget) {
    $leafTarget = [System.IO.Path]::GetFullPath($LeafTarget)
} elseif ($onWindows) {
    if ([string]::IsNullOrWhiteSpace($env:APPDATA)) {
        throw '$env:APPDATA is not set; pass -LeafTarget explicitly.'
    }
    $leafTarget = [System.IO.Path]::GetFullPath((Join-Path $env:APPDATA 'leaf'))
} else {
    $base = $env:XDG_CONFIG_HOME
    if ([string]::IsNullOrWhiteSpace($base)) { $base = Join-Path $HOME '.config' }
    $leafTarget = [System.IO.Path]::GetFullPath((Join-Path $base 'leaf'))
}
if (-not $NoLeaf -and $leafTarget -eq [System.IO.Path]::GetFullPath($HOME)) {
    throw 'refusing to use HOME itself as the leaf config directory; pass -LeafTarget explicitly'
}

# zellij on Windows keeps its config in a subdirectory of %APPDATA%\Zellij;
# elsewhere it is $XDG_CONFIG_HOME/zellij. Link exactly where `zellij setup
# --check` looks, so the themes/ and layouts/ subdirectories come along.
if ($ZellijTarget) {
    $zellijTarget = [System.IO.Path]::GetFullPath($ZellijTarget)
} elseif ($onWindows) {
    if ([string]::IsNullOrWhiteSpace($env:APPDATA)) {
        throw '$env:APPDATA is not set; pass -ZellijTarget explicitly.'
    }
    $zellijTarget = [System.IO.Path]::GetFullPath((Join-Path $env:APPDATA 'Zellij\config'))
} else {
    $base = $env:XDG_CONFIG_HOME
    if ([string]::IsNullOrWhiteSpace($base)) { $base = Join-Path $HOME '.config' }
    $zellijTarget = [System.IO.Path]::GetFullPath((Join-Path $base 'zellij'))
}
if (-not $NoZellij -and $zellijTarget -eq [System.IO.Path]::GetFullPath($HOME)) {
    throw 'refusing to use HOME itself as the zellij config directory; pass -ZellijTarget explicitly'
}

# Alacritty on Windows keeps its config in %APPDATA%\alacritty; elsewhere it is
# $XDG_CONFIG_HOME/alacritty. Link exactly where Alacritty looks, so the
# relative `import = ["themes/rose-pine.toml"]` inside the config keeps working.
if ($AlacrittyTarget) {
    $alacrittyTarget = [System.IO.Path]::GetFullPath($AlacrittyTarget)
} elseif ($onWindows) {
    if ([string]::IsNullOrWhiteSpace($env:APPDATA)) {
        throw '$env:APPDATA is not set; pass -AlacrittyTarget explicitly.'
    }
    $alacrittyTarget = [System.IO.Path]::GetFullPath((Join-Path $env:APPDATA 'alacritty'))
} else {
    $base = $env:XDG_CONFIG_HOME
    if ([string]::IsNullOrWhiteSpace($base)) { $base = Join-Path $HOME '.config' }
    $alacrittyTarget = [System.IO.Path]::GetFullPath((Join-Path $base 'alacritty'))
}
if (-not $NoAlacritty -and $alacrittyTarget -eq [System.IO.Path]::GetFullPath($HOME)) {
    throw 'refusing to use HOME itself as the Alacritty config directory; pass -AlacrittyTarget explicitly'
}

# WezTerm honors $XDG_CONFIG_HOME/wezterm (default ~/.config/wezterm) on every
# platform, Windows included; a junction needs no Administrator rights.
if ($WezTermTarget) {
    $wezTermTarget = [System.IO.Path]::GetFullPath($WezTermTarget)
} else {
    $base = $env:XDG_CONFIG_HOME
    if ([string]::IsNullOrWhiteSpace($base)) { $base = Join-Path $HOME '.config' }
    $wezTermTarget = [System.IO.Path]::GetFullPath((Join-Path $base 'wezterm'))
}
if (-not $NoWezTerm -and $wezTermTarget -eq [System.IO.Path]::GetFullPath($HOME)) {
    throw 'refusing to use HOME itself as the WezTerm config directory; pass -WezTermTarget explicitly'
}

if ($DshHome) {
    $dshHome = [System.IO.Path]::GetFullPath($DshHome)
} elseif (-not [string]::IsNullOrWhiteSpace($env:DSH_HOME)) {
    $dshHome = [System.IO.Path]::GetFullPath($env:DSH_HOME)
} else {
    $dshHome = [System.IO.Path]::GetFullPath((Join-Path $HOME '.dsh'))
}
if (-not $NoDsh -and $dshHome -eq [System.IO.Path]::GetFullPath($HOME)) {
    throw 'refusing to use HOME itself as the dsh home; pass -DshHome explicitly'
}

# --- banner ------------------------------------------------------------------

Write-Step "dotfiles : $PSScriptRoot"
Write-Step "nvim dir : $Target"
foreach ($t in $emacsTargets) { Write-Step "emacs dir: $t" }
if ($NoLeaf) { Write-Info 'leaf dir : skipped (-NoLeaf)' }
else { Write-Step "leaf dir : $leafTarget" }
if ($NoZellij) { Write-Info 'zellij   : skipped (-NoZellij)' }
else { Write-Step "zellij   : $zellijTarget" }
if ($NoAlacritty) { Write-Info 'alacritty: skipped (-NoAlacritty)' }
else { Write-Step "alacritty: $alacrittyTarget" }
if ($NoWezTerm) { Write-Info 'wezterm  : skipped (-NoWezTerm)' }
else { Write-Step "wezterm  : $wezTermTarget" }
if ($NoDsh) { Write-Info 'dsh      : skipped (-NoDsh)' }
else { Write-Step "dsh home : $dshHome" }
if ($DryRun) { Write-Warn 'dry run: nothing will be changed' }

# --- optional git pull -------------------------------------------------------

if ($Update) {
    if (Test-Path -LiteralPath (Join-Path $PSScriptRoot '.git')) {
        if (-not (Test-Command 'git')) {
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
                & git -C $PSScriptRoot checkout -- nvim/lazy-lock.json 2>$null | Out-Null
                & git -C $PSScriptRoot pull --ff-only
                if ($LASTEXITCODE -ne 0) { throw 'git pull failed; run `git -C <repo> status` and retry.' }
                Write-Ok 'repository up to date'
            }
        }
    } else {
        Write-Warn 'not a git checkout; -Update ignored'
    }
}

# --- steps -------------------------------------------------------------------

if ($NoDeps) {
    Write-Info 'skipping external dependencies (-NoDeps)'
} else {
    & (Join-Path $stepsDir 'deps.ps1') -DryRun:$DryRun
}

& (Join-Path $stepsDir 'nvim.ps1') -Source $sourceNvim -Target $Target `
    -RepoRoot $PSScriptRoot -DryRun:$DryRun -NoPlugins:$NoPlugins

& (Join-Path $stepsDir 'emacs.ps1') -Source $sourceEmacs -Targets $emacsTargets -DryRun:$DryRun

if ($NoLeaf) {
    Write-Info 'skipping leaf configuration (-NoLeaf)'
} else {
    & (Join-Path $stepsDir 'leaf.ps1') -Source $sourceLeaf -Target $leafTarget -DryRun:$DryRun
}

if ($NoZellij) {
    Write-Info 'skipping zellij configuration (-NoZellij)'
} else {
    & (Join-Path $stepsDir 'zellij.ps1') -Source $sourceZellij -Target $zellijTarget -DryRun:$DryRun
}

if ($NoWezTerm) {
    Write-Info 'skipping WezTerm configuration (-NoWezTerm)'
} else {
    & (Join-Path $stepsDir 'wezterm.ps1') -Source $sourceWezTerm -Target $wezTermTarget -DryRun:$DryRun
}

if ($NoAlacritty) {
    Write-Info 'skipping Alacritty configuration (-NoAlacritty)'
} else {
    & (Join-Path $stepsDir 'alacritty.ps1') -Source $sourceAlacritty -Target $alacrittyTarget -DryRun:$DryRun
}

if ($NoDsh) {
    Write-Info 'skipping dsh configuration (-NoDsh)'
} else {
    & (Join-Path $stepsDir 'dsh.ps1') -RepoRoot $PSScriptRoot -DshHome $dshHome `
        -DryRun:$DryRun -DshNoInstall:$DshNoInstall
}

# --- done --------------------------------------------------------------------

Write-Host ''
if ($DryRun) {
    Write-Warn 'dry run complete. Re-run without -DryRun to apply.'
    return
}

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
if (-not $NoLeaf) { Write-Info "leaf  : $leafTarget" }
if (-not $NoZellij) { Write-Info "zellij: $zellijTarget" }
if (-not $NoAlacritty) { Write-Info "alacritty: $alacrittyTarget" }
if (-not $NoWezTerm) { Write-Info "wezterm: $wezTermTarget" }
if (-not $NoDsh) {
    Write-Info "dsh    : $dshHome"
    if ($onWindows) { Write-Info 'dsh profile: desktop (Electron app) - brush lane from the home patch' }
    else { Write-Info 'dsh profile: web - bash from the shipped base; API key lives outside the repo' }
}
if (Test-Command 'emacs') {
    Write-Info 'Doom core is not versioned here: clone it to ~/.config/emacs, then run doom sync.'
} else {
    Write-Warn 'emacs is not on PATH; install Emacs, clone Doom to ~/.config/emacs, then run doom sync.'
}
