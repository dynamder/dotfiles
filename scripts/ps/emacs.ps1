# Link the Doom config ($DOOMDIR) into one or more target directories.
#
# Doom looks for its config in ~/.config/doom when HOME is inherited, and in
# %APPDATA%\.doom.d when Emacs has to invent HOME, so install.ps1 passes both.
#
# Runnable on its own:
#   .\scripts\ps\emacs.ps1 -Source .\emacs -Targets "$HOME\.config\doom" -DryRun
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string[]]$Targets,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

foreach ($target in $Targets) {
    Install-Link -Source $Source -Target $target -Label 'emacs' -DryRun:$DryRun
}
