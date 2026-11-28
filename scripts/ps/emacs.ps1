# Link the Emacs config into one or more target directories.
#
# On Windows Emacs picks its config directory from the environment that starts
# it, so install.ps1 passes both %APPDATA%\.emacs.d and ~\.emacs.d.
#
# Runnable on its own:
#   .\scripts\ps\emacs.ps1 -Source .\emacs -Targets "$HOME\.emacs.d" -DryRun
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
