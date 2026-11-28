# Install the external programs the nvim/emacs config shells out to.
#
# Called by install.ps1; runnable on its own:
#   powershell -ExecutionPolicy Bypass -File .\scripts\ps\deps.ps1 -DryRun
#
# A command that already exists is skipped WITHOUT a version check -- the
# warning says so, because "found" does not mean "new enough".
[CmdletBinding()]
param([switch]$DryRun)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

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

Write-Step 'external dependencies'
if (-not (Test-Command 'winget')) {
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
