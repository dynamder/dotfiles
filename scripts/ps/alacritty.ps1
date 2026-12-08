# Link the Alacritty configuration.
#
# Called by install.ps1; runnable on its own:
#   .\scripts\ps\alacritty.ps1 -Source .\alacritty -Target "$env:APPDATA\alacritty" -DryRun
#
# Alacritty looks for %APPDATA%\alacritty\alacritty.toml on Windows and
# ${XDG_CONFIG_HOME:-~/.config}/alacritty/alacritty.toml elsewhere. The whole
# directory is linked at once (alacritty.toml + themes\), so the relative
# `import = ["themes/rose-pine.toml"]` keeps resolving. Alacritty only reads
# from it, which makes a junction safe here.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Target,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-Path -LiteralPath (Join-Path $Source 'alacritty.toml'))) {
    throw "Cannot find alacritty.toml in $Source; run this from the dotfiles repository."
}

Install-Link -Source $Source -Target $Target -Label 'alacritty' -DryRun:$DryRun

if (-not (Test-Command 'alacritty')) {
    Write-Warn 'alacritty is not on PATH; the config is linked but stays unread until alacritty is installed'
    Write-Info 'winget install Alacritty.Alacritty, or see alacritty/README.md'
}
