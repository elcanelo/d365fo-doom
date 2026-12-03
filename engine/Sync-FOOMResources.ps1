<#
.SYNOPSIS
    Copies the FOOM web files into the shapes D365 resources expect.
.DESCRIPTION
    Stages FOOM_DoomEngine.js, FOOM_DoomPlayer.js, FOOM_DoomControl.js and FOOM_DoomControl.htm in dist\resources
    (pick them from there when adding the resources in Visual Studio). Once the resources exist in the FOOM model,
    the same files are also copied over the model's AxResource\ResourceContent copies, so an engine rebuild only
    needs this script plus a VS build/deploy.
    Run engine\build.ps1 first: the script needs dist\doom.js, even when only the web files changed.
.EXAMPLE
    .\engine\Sync-FOOMResources.ps1
.NOTES
    SPDX-License-Identifier: GPL-2.0-or-later
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$staging = Join-Path $root 'dist\resources'
$content = Join-Path $root 'FOOM\FOOM\AxResource\ResourceContent'

$files = @(
    @{ Source = 'dist\doom.js';             Name = 'FOOM_DoomEngine.js';   Folder = 'Scripts' },
    @{ Source = 'web\FOOM_DoomPlayer.js';      Name = 'FOOM_DoomPlayer.js';   Folder = 'Scripts' },
    @{ Source = 'web\FOOM_DoomControl.js';  Name = 'FOOM_DoomControl.js';  Folder = 'Scripts' },
    @{ Source = 'web\FOOM_DoomControl.htm'; Name = 'FOOM_DoomControl.htm'; Folder = 'Html' }
)

New-Item -ItemType Directory -Force $staging | Out-Null
foreach ($f in $files) {
    $src = Join-Path $root $f.Source
    if (-not (Test-Path $src)) {
        throw "$($f.Source) not found. Run engine\build.ps1 first."
    }
    Copy-Item $src (Join-Path $staging $f.Name) -Force

    $modelCopy = Join-Path $content (Join-Path $f.Folder $f.Name)
    if (Test-Path $modelCopy) {
        Copy-Item $src $modelCopy -Force
        Write-Host "Updated model resource $($f.Folder)\$($f.Name)"
    }
    else {
        Write-Host "Staged $($f.Name) (not in the model yet - add it in Visual Studio)"
    }
}
Write-Host "Staging folder: $staging"
