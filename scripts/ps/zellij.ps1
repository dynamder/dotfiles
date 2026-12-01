# Link the zellij configuration.
#
# Called by install.ps1; runnable on its own:
#   .\scripts\ps\zellij.ps1 -Source .\zellij -Target "$env:APPDATA\Zellij\config" -DryRun
#
# zellij resolves its own config directory (%APPDATA%\Zellij\config on Windows,
# $XDG_CONFIG_HOME/zellij elsewhere), so the whole directory is linked at once:
# config.kdl plus themes/ and layouts/. zellij only reads from it, which makes
# a junction safe here.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Target,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-Path -LiteralPath (Join-Path $Source 'config.kdl'))) {
    throw "Cannot find config.kdl in $Source; run this from the dotfiles repository."
}

Install-Link -Source $Source -Target $Target -Label 'zellij' -DryRun:$DryRun

if (-not (Test-Command 'zellij')) {
    Write-Warn 'zellij is not on PATH; the config is linked but stays unread until zellij is installed'
    Write-Info 'cargo install --locked zellij (see https://zellij.dev/documentation/installation)'
}
