<#
.SYNOPSIS
    Builds an X++ model into a unified deployable package (TemplatePackage.dll) from the
    command line, without Visual Studio.

.DESCRIPTION
    Local only: never contacts the environment, never changes the repo (FOOM\bin is not touched).
    Deploy the result with scripts\Deploy-UnifiedPackage.ps1.

    1. Compile X++ (xppc.exe) and labels (LabelC.exe) into a staging copy of the module.
       Stops on any compile error, on a non-zero exit code, or when the DLL was not rebuilt.
    2. Runtime package (CreatePackage.psm1 New-XppRuntimePackage) and deployable zip
       (AXCreateDeployablePackageBase.dll: CreateMetadataPackage + MergePackage into
       BaseMetadataDeployablePackage.zip).
    3. Unified package (ModelUtil.exe -convertToUnifiedPackage). ModelUtil writes the module
       name in lowercase; it is set back to the model's own name, and the module zip
       renamed to match, as Visual Studio does. ModelUtil also always writes PackageType
       Release + DBSync Full; these are set to -PackageType / -DbSync.

    All tools come from the SDK that Visual Studio / pac downloaded for the environment
    (%LOCALAPPDATA%\Microsoft\Dynamics365\<appVersion>\PackagesLocalDirectory). No LCS NuGet
    packages are needed. This calls the compiler tools directly rather than using
    `pac package compile`.

    The UDE applies the package type and DB sync written in the package
    (fnomoduledefinition.json), and records them in msprov_fnopackage:
    - Dev + None (default, what Visual Studio ships): code only. Use when no
      table, field, index, view or data entity changed; sync separately when they did.
    - Dev + Full: code, then a full DB sync.
    - Release (+ Full): a release package; the server always runs a full DB sync.

.PARAMETER Model
    Model to build. The package folder, the descriptor and the model must all have this name.
.PARAMETER AppVersion
    Four-part version of an installed SDK: a folder name under %LOCALAPPDATA%\Microsoft\Dynamics365.
    Required unless -EnvironmentUrlPattern is given; takes precedence over it.
.PARAMETER EnvironmentUrlPattern
    Wildcard pattern matched against the environment URLs in pac's local SDK registry. The newest
    matching SDK is used.
.PARAMETER OutputRoot
    Folder for build output. Each build gets its own timestamped subfolder; latest.txt points to the
    newest package.
.PARAMETER PackageVersion
    Version number of the runtime package.
.PARAMETER PackageType
    Dev (default) or Release. Release requires -DbSync Full.
.PARAMETER DbSync
    Database sync that the environment runs after it applies the package: None (default) or Full.
.EXAMPLE
    .\scripts\Build-UnifiedPackage.ps1 -EnvironmentUrlPattern '*your-dev-environment*'
.EXAMPLE
    .\scripts\Build-UnifiedPackage.ps1 -AppVersion 10.0.2527.208 -DbSync Full
.EXAMPLE
    .\scripts\Build-UnifiedPackage.ps1 -AppVersion 10.0.2527.208 -OutputRoot C:\Temp\FOOM-builds
.NOTES
    SPDX-License-Identifier: GPL-2.0-or-later
#>
[CmdletBinding()]
param(
    [string]$Model = 'FOOM',
    # Supply an installed SDK version, or explicitly select an environment's registered SDK.
    [string]$AppVersion,
    [string]$EnvironmentUrlPattern,
    [string]$OutputRoot = (Join-Path $env:TEMP 'FOOM-UnifiedBuild'),
    [string]$PackageVersion = '1.0.0.0',
    [ValidateSet('Dev', 'Release')]
    [string]$PackageType = 'Dev',
    # DB sync the UDE runs after applying the package. Release packages always get Full.
    [ValidateSet('None', 'Full')]
    [string]$DbSync = 'None'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path $PSScriptRoot -Parent
$started = Get-Date
$timer = [Diagnostics.Stopwatch]::StartNew()

function Write-Step([string]$text) { Write-Host "`n== $text" -ForegroundColor Cyan }
function Stop-Build([string]$text) { Write-Host "BUILD FAILED: $text" -ForegroundColor Red; exit 1 }
function Invoke-Native {
    # Windows PowerShell 5.1 turns native stderr into terminating errors under 'Stop';
    # rely on $LASTEXITCODE instead.
    param([string]$Exe, [string[]]$Arguments, [string]$LogFile)
    $ErrorActionPreference = 'Continue'
    & $Exe @Arguments *> $LogFile
    return $LASTEXITCODE
}

# --- 0. Resolve the SDK and check the tools ------------------------------------------------
Write-Step "0. SDK and tools"
if ($PackageType -eq 'Release' -and $DbSync -ne 'Full') { Stop-Build 'a Release package always runs a full DB sync on the server: use -DbSync Full, or -PackageType Dev.' }
if (-not $AppVersion) {
    if (-not $EnvironmentUrlPattern) {
        Stop-Build 'Pass -AppVersion for an installed SDK, or -EnvironmentUrlPattern to select one from the pac SDK registry.'
    }
    $sdks = Join-Path $env:LOCALAPPDATA 'Microsoft\PowerAppsCLI\xpp\sdks.json'
    if (Test-Path $sdks) {
        # PowerShell 5.1's ConvertFrom-Json emits the array as one object: unroll it. pac keeps older SDKs
        # registered after an environment upgrade, so take the newest; an older SDK builds packages the
        # upgraded environment rejects (Dev module platform version mismatch).
        $entry = Get-Content $sdks -Raw | ConvertFrom-Json | ForEach-Object { $_ } |
            Where-Object { $_.environmentUrl -like $EnvironmentUrlPattern } |
            Sort-Object { [version]$_.appVersion } -Descending | Select-Object -First 1
        if ($entry) { $AppVersion = $entry.appVersion }
    }
    if (-not $AppVersion) { Stop-Build "No SDK registered for $EnvironmentUrlPattern in $sdks. Pass -AppVersion (a folder under %LOCALAPPDATA%\Microsoft\Dynamics365)." }
}
$sdk = Join-Path $env:LOCALAPPDATA "Microsoft\Dynamics365\$AppVersion\PackagesLocalDirectory"
$bin = Join-Path $sdk 'bin'
$tools = [ordered]@{
    xppc       = Join-Path $bin 'xppc.exe'
    labelc     = Join-Path $bin 'LabelC.exe'
    modelutil  = Join-Path $bin 'ModelUtil.exe'
    createpkg  = Join-Path $bin 'CreatePackage.psm1'
    pkgbase    = Join-Path $bin 'Microsoft.Dynamics.AXCreateDeployablePackageBase.dll'
    basezip    = Join-Path $bin 'BaseMetadataDeployablePackage.zip'
}
foreach ($t in $tools.GetEnumerator()) { if (-not (Test-Path $t.Value)) { Stop-Build "$($t.Key) not found: $($t.Value)" } }

# LabelC needs csc.exe, al.exe and resgen.exe; outside Visual Studio they are not on PATH.
$cscPath = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$sdkTools = Get-ChildItem "${env:ProgramFiles(x86)}\Microsoft SDKs\Windows\v10.0A\bin" -Directory -Filter 'NETFX 4.8*Tools' -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
if (-not (Test-Path (Join-Path $cscPath 'csc.exe'))) { Stop-Build "csc.exe not found in $cscPath" }
if (-not $sdkTools -or -not (Test-Path (Join-Path $sdkTools 'al.exe'))) { Stop-Build 'al.exe/resgen.exe not found (install the .NET Framework 4.8 developer pack / Windows SDK NETFX tools).' }
# CreatePackage.psm1 packs with C:\DynamicsTools\nuget.exe, else nuget.exe on PATH.
if (-not (Test-Path 'C:\DynamicsTools\nuget.exe') -and -not (Get-Command nuget.exe -ErrorAction SilentlyContinue)) { Stop-Build 'nuget.exe not found on PATH or in C:\DynamicsTools.' }

$descriptor = Join-Path $repoRoot "$Model\Descriptor\$Model.xml"
if (-not (Test-Path $descriptor)) { Stop-Build "Model descriptor not found: $descriptor" }

$compilerVersion = (Get-Item $tools.xppc).VersionInfo.FileVersion
$ErrorActionPreference = 'Continue'   # a repo without commits makes rev-parse write to stderr
$commit = (& git -C $repoRoot rev-parse --short HEAD 2>$null)
if ($LASTEXITCODE -ne 0 -or -not $commit) { $commit = 'no-commit' }
$dirty = [bool](& git -C $repoRoot status --porcelain 2>$null)
$ErrorActionPreference = 'Stop'
$out = Join-Path $OutputRoot ($started.ToString('yyyyMMdd-HHmmss'))
$stage = Join-Path $out 'stage'
$logs = Join-Path $out 'logs'
New-Item -ItemType Directory -Force $stage, $logs | Out-Null
Write-Host "Model $Model | SDK $AppVersion | xppc $compilerVersion | source $commit$(if ($dirty) { ' + uncommitted changes' })"
Write-Host "Output: $out"

# --- 1. Compile ----------------------------------------------------------------------------
Write-Step "1a. Compile X++ (xppc)"
$moduleOut = Join-Path $stage $Model
$moduleBin = Join-Path $moduleOut 'bin'
New-Item -ItemType Directory -Force $moduleBin | Out-Null
$xmlLog = Join-Path $logs 'xppc.xml'
$exit = Invoke-Native $tools.xppc @(
    "-metadata=$repoRoot", "-compilermetadata=$sdk", "-modelmodule=$Model", "-output=$moduleBin",
    "-referenceFolder=$sdk", "-referenceFolder=$repoRoot", "-xmllog=$xmlLog"
) (Join-Path $logs 'xppc.log')
# xppc can print "compilation completed" and still exit -1 (e.g. missing metadata path): trust
# the exit code, the XML log and the DLL timestamp, not the console text.
$errors = 0; $warnings = 0
if (Test-Path $xmlLog) {
    [xml]$diag = Get-Content $xmlLog
    $items = @($diag.SelectNodes('//Diagnostic'))
    $errors = @($items | Where-Object { $_.Severity -eq 'Error' }).Count
    $warnings = @($items | Where-Object { $_.Severity -eq 'Warning' }).Count
    $items | Where-Object { $_.Severity -eq 'Error' } | Select-Object -First 10 |
        ForEach-Object { Write-Host "  ERROR $($_.Path): $($_.Message)" -ForegroundColor Red }
}
$dll = Join-Path $moduleBin "Dynamics.AX.$Model.dll"
if ($exit -ne 0) { Stop-Build "xppc exited with $exit (see $logs\xppc.log)" }
if ($errors -gt 0) { Stop-Build "$errors compile error(s)" }
if (-not (Test-Path $dll) -or (Get-Item $dll).LastWriteTime -lt $started) { Stop-Build "Dynamics.AX.$Model.dll was not rebuilt" }
Write-Host "xppc: exit 0, $errors errors, $warnings warnings"

Write-Step "1b. Compile labels (LabelC)"
# LabelC 7.0.8199 (SDK 10.0.2790) finds its own compilers and rejects -CompilerPath / -SdkToolsPath
# with its usage text, although the usage still lists them. Older versions need both paths, since
# csc.exe, al.exe and resgen.exe are not on PATH outside Visual Studio: pass them only as a fallback.
$labelArgs = @("-Metadata=$repoRoot", "-Output=$moduleOut", "-ModelModule=$Model",
    "-OutLog=$logs\labels.out.log", "-ErrLog=$logs\labels.err.log")
$exit = Invoke-Native $tools.labelc $labelArgs (Join-Path $logs 'labelc.log')
if ($exit -ne 0) {
    Write-Host "LabelC exited with $exit without tool paths; retrying with -CompilerPath / -SdkToolsPath"
    $exit = Invoke-Native $tools.labelc ($labelArgs + "-CompilerPath=$cscPath", "-SdkToolsPath=$sdkTools") (Join-Path $logs 'labelc-toolpaths.log')
}
if ($exit -ne 0) { Stop-Build "LabelC exited with $exit (see $logs\labels.err.log)" }
if ((Test-Path "$logs\labels.err.log") -and (Get-Item "$logs\labels.err.log").Length -gt 0) { Stop-Build "LabelC wrote errors (see $logs\labels.err.log)" }
Write-Host "LabelC: exit 0, $(@(Get-ChildItem (Join-Path $moduleOut 'Resources') -Recurse -Filter *.dll -ErrorAction SilentlyContinue).Count) resource assemblies"

# --- 2. Runtime package and deployable zip -------------------------------------------------
# Both run in a child process: CreatePackage.psm1 sets strict mode and loads metadata assemblies.
Write-Step "2a. Runtime package (New-XppRuntimePackage)"
$pkgDir = Join-Path $out 'pkg'
New-Item -ItemType Directory -Force $pkgDir | Out-Null
$cmd = "& { `$ErrorActionPreference='Stop'; Import-Module '$($tools.createpkg)'; " +
       "New-XppRuntimePackage -packageName '$Model' -packageDrop '$moduleOut' -outputDir '$pkgDir' " +
       "-metadataDir '$repoRoot' -packageVersion '$PackageVersion' -binDir '$bin' -webRoot '' | Out-Null }"
$exit = Invoke-Native 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $cmd) (Join-Path $logs 'runtime-package.log')
$payload = Get-ChildItem (Join-Path $pkgDir 'files') -Filter "dynamicsax-$Model.*.zip" -ErrorAction SilentlyContinue
if ($exit -ne 0 -or -not (Get-ChildItem $pkgDir -Filter "dynamicsax-$Model.*.nupkg") -or -not $payload) {
    Stop-Build "runtime package not created (see $logs\runtime-package.log)"
}
Write-Host "Runtime package: $((Get-ChildItem $pkgDir -Filter *.nupkg).Name) + files\$($payload.Name)"

Write-Step "2b. Deployable zip (CreateMetadataPackage + MergePackage)"
$deployZip = Join-Path $out "AXDeployableRuntime_$Model.zip"
$tempZip = Join-Path $out "temp_$Model.zip"
$cmd = "& { `$ErrorActionPreference='Stop'; Add-Type -Path '$($tools.pkgbase)'; " +
       "[Microsoft.Dynamics.AXCreateDeployablePackageBase.BuildDeployablePackages]::CreateMetadataPackage('$pkgDir', '$tempZip') | Out-Null; " +
       "[Microsoft.Dynamics.AXCreateDeployablePackageBase.BuildDeployablePackages]::MergePackage('$($tools.basezip)', '$tempZip', '$deployZip', `$true, [String]::Empty) | Out-Null }"
$exit = Invoke-Native 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $cmd) (Join-Path $logs 'deployable-package.log')
if ($exit -ne 0 -or -not (Test-Path $deployZip)) { Stop-Build "deployable zip not created (see $logs\deployable-package.log)" }
Remove-Item $tempZip -ErrorAction SilentlyContinue
Write-Host "Deployable zip: $([math]::Round((Get-Item $deployZip).Length / 1MB, 1)) MB"

# --- 3. Unified package --------------------------------------------------------------------
Write-Step "3. Unified package (ModelUtil -convertToUnifiedPackage)"
$unified = Join-Path $out 'unified'
New-Item -ItemType Directory -Force $unified, (Join-Path $out 'convert-tmp') | Out-Null
$exit = Invoke-Native $tools.modelutil @(
    '-convertToUnifiedPackage', "-file=$deployZip", "-outputpath=$unified", "-intermediateTempRootPath=$(Join-Path $out 'convert-tmp')"
) (Join-Path $logs 'modelutil.log')
$templatePackage = Join-Path $unified 'TemplatePackage.dll'
if ($exit -ne 0 -or -not (Test-Path $templatePackage)) { Stop-Build "ModelUtil conversion failed (see $logs\modelutil.log)" }
Remove-Item (Join-Path $out 'convert-tmp') -Recurse -Force -ErrorAction SilentlyContinue

# Restore the module name casing (ModelUtil lowercases it); VS ships "FOOM" / FOOM_<ver>_managed.zip.
# Set the package type and DB sync (ModelUtil always writes Release + Full).
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$assets = Join-Path $unified 'PackageAssets'
$moduleZip = Get-ChildItem $assets -Filter '*_managed.zip' | Where-Object { $_.Name -like "$($Model)_*" -and $_.Name -notlike 'DefaultDevSolution*' } | Select-Object -First 1
if (-not $moduleZip) { Stop-Build "module zip not found in $assets" }
$zip = [IO.Compression.ZipFile]::Open($moduleZip.FullName, 'Update')
try {
    $entry = $zip.GetEntry('fnomoduledefinition.json')
    $reader = New-Object IO.StreamReader($entry.Open()); $json = $reader.ReadToEnd(); $reader.Close()
    $json = [regex]::Replace($json, '("Module":\s*\{\s*"Name":\s*)"[^"]*"', "`$1`"$Model`"")
    $json = [regex]::Replace($json, '("PackageType":\s*)"[^"]*"', "`$1`"$PackageType`"")
    $json = [regex]::Replace($json, '("DBSync":\s*\{\s*"SyncKind":\s*)"[^"]*"', "`$1`"$DbSync`"")
    $entry.Delete()
    $writer = New-Object IO.StreamWriter($zip.CreateEntry('fnomoduledefinition.json').Open(), (New-Object Text.UTF8Encoding($false)))
    $writer.Write($json); $writer.Close()
} finally { $zip.Dispose() }
$newName = $Model + $moduleZip.Name.Substring($Model.Length)
if ($moduleZip.Name -cne $newName) {
    Rename-Item $moduleZip.FullName "$newName.tmp"; Rename-Item (Join-Path $assets "$newName.tmp") $newName
    $importConfig = Join-Path $assets 'ImportConfig.xml'   # UTF-16 LE with BOM
    $text = [IO.File]::ReadAllText($importConfig)
    [IO.File]::WriteAllText($importConfig, $text.Replace("filename=`"$($moduleZip.Name)`"", "filename=`"$newName`""), [Text.Encoding]::Unicode)
    if ([IO.File]::ReadAllText($importConfig) -notmatch [regex]::Escape("filename=`"$newName`"")) { Stop-Build 'ImportConfig.xml was not updated' }
}
$definition = $json | ConvertFrom-Json
if ($definition.Module.Name -cne $Model -or $definition.PackageType -ne $PackageType -or $definition.DBSync.SyncKind -ne $DbSync) {
    Stop-Build "fnomoduledefinition.json was not updated (module $($definition.Module.Name), $($definition.PackageType), DBSync $($definition.DBSync.SyncKind))"
}
Write-Host "TemplatePackage.dll: module $($definition.Module.Name) ($newName), $($definition.PackageType), DBSync $($definition.DBSync.SyncKind), platform $($definition.Versions.Platform)"

# --- Summary ------------------------------------------------------------------------------
$summary = [ordered]@{
    model            = $Model
    appVersion       = $AppVersion
    compilerVersion  = $compilerVersion
    sourceCommit     = $commit
    uncommitted      = $dirty
    builtAtUtc       = $started.ToUniversalTime().ToString('o')
    durationSeconds  = [int]$timer.Elapsed.TotalSeconds
    compileErrors    = $errors
    compileWarnings  = $warnings
    packageType      = $definition.PackageType
    dbSync           = $definition.DBSync.SyncKind
    moduleZip        = $newName
    templatePackage  = $templatePackage
}
$summary | ConvertTo-Json | Set-Content (Join-Path $out 'build-summary.json') -Encoding UTF8
Set-Content (Join-Path $OutputRoot 'latest.txt') $templatePackage -Encoding UTF8

Write-Host "`nBuild OK in $($summary.durationSeconds)s: $templatePackage" -ForegroundColor Green
Write-Host "Next: .\scripts\Deploy-UnifiedPackage.ps1   (dry run; shows the target first)"
