# Link the leaf markdown viewer configuration.
#
# Called by install.ps1; runnable on its own:
#   .\scripts\ps\leaf.ps1 -Source .\leaf -Target "$env:APPDATA\leaf" -DryRun
#
# leaf resolves its own config directory (APPDATA on Windows, XDG on Linux), so
# the whole directory is linked at once: config.toml plus themes/*.toml. leaf
# itself only ever reads from it, which makes a junction safe here.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Target,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-Path -LiteralPath (Join-Path $Source 'config.toml'))) {
    throw "Cannot find config.toml in $Source; run this from the dotfiles repository."
}

Install-Link -Source $Source -Target $Target -Label 'leaf' -DryRun:$DryRun

if (-not (Test-Command 'leaf')) {
    Write-Warn 'leaf is not on PATH; the config is linked but stays unread until leaf is installed'
    Write-Info 'cargo install leaf (see https://leaf.rivolink.mg/docs/installation/)'
}
