# Link the WezTerm configuration.
#
# Called by install.ps1; runnable on its own:
#   .\scripts\ps\wezterm.ps1 -Source .\wezterm -Target "$HOME\.config\wezterm" -DryRun
#
# WezTerm resolves its own config directory: %USERPROFILE%\.config\wezterm on
# Windows, ${XDG_CONFIG_HOME:-~/.config}/wezterm elsewhere. The whole directory
# is linked at once (wezterm.lua + theme.lua + README) so extra files
# come along; WezTerm only reads from it, which makes a junction safe here.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Target,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-Path -LiteralPath (Join-Path $Source 'wezterm.lua'))) {
    throw "Cannot find wezterm.lua in $Source; run this from the dotfiles repository."
}

Install-Link -Source $Source -Target $Target -Label 'wezterm' -DryRun:$DryRun

if (-not (Test-Command 'wezterm')) {
    Write-Warn 'wezterm is not on PATH; the config is linked but stays unread until wezterm is installed'
    Write-Info 'winget install wez.wezterm, or install a nightly build (see wezterm/README.md)'
}
