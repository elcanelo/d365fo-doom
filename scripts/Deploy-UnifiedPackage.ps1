<#
.SYNOPSIS
    Deploys a unified package built by Build-UnifiedPackage.ps1 to an explicitly selected development UDE with
    `pac package deploy`, then checks the F&O module registry.

.DESCRIPTION
    Dry run by default: shows the package, the target environment and the current registry
    state (all read-only) and changes nothing. Pass -Execute (after reviewing the
    dry-run output) to deploy.

    - Requires -ExpectedEnvironmentUrl; pac's active auth profile must point at that environment.
    - Refuses a package built against a newer SDK than the environment runs.
    - Uses the regular (non-preview) Dataverse package path: no --package-type erp flags.
      The UDE applies the package type and DB sync written in the package (see
      Build-UnifiedPackage.ps1). The environment is busy until deployment finishes; duration
      depends on the environment and DB sync option.
    - Judges the result from the deploy log ("Result:SUCCESS"), not from pac's exit code: pac
      returns 0 even when a command fails.
    - Afterwards, checks that msprov_fnomodule still has exactly one row for the model, and
      that the new msprov_fnopackage record has the package type and DB sync of the package.

    Undo: deploy the model from Visual Studio (Deploy Models to Online Environment, FOOM).
.PARAMETER PackagePath
    TemplatePackage.dll to deploy. Default: the latest build in -OutputRoot.
.PARAMETER Model
    Model that the package must contain.
.PARAMETER ExpectedEnvironmentUrl
    Dataverse organization URL of the development environment (not the F&O URL). The script stops
    when pac's active profile points anywhere else. It can't tell whether this is production.
.PARAMETER OutputRoot
    The -OutputRoot used for the build.
.PARAMETER Execute
    Deploys the package. Without it, the script only previews.
.EXAMPLE
    .\scripts\Deploy-UnifiedPackage.ps1 -ExpectedEnvironmentUrl https://your-dev-org.crm.dynamics.com/

    Previews the deployment without changing anything.
.EXAMPLE
    .\scripts\Deploy-UnifiedPackage.ps1 -ExpectedEnvironmentUrl https://your-dev-org.crm.dynamics.com/ -Execute

    Deploys the latest build.
.NOTES
    Output and logs can include your sign-in email and environment URLs. Remove them before sharing.
    SPDX-License-Identifier: GPL-2.0-or-later
#>
[CmdletBinding()]
param(
    # TemplatePackage.dll to deploy. Default: the latest build of Build-UnifiedPackage.ps1.
    [string]$PackagePath,
    [string]$Model = 'FOOM',
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$ExpectedEnvironmentUrl,
    [string]$OutputRoot = (Join-Path $env:TEMP 'FOOM-UnifiedBuild'),
    [switch]$Execute
)

$ErrorActionPreference = 'Stop'

function Write-Step([string]$text) { Write-Host "`n== $text" -ForegroundColor Cyan }
function Stop-Deploy([string]$text) { Write-Host "STOPPED: $text" -ForegroundColor Red; exit 1 }
function Invoke-Pac {
    # pac writes progress to stderr and returns 0 on many failures: capture everything and let
    # the caller judge the text.
    $ErrorActionPreference = 'Continue'
    (& pac @args 2>&1 | ForEach-Object { "$_" }) -join "`n"
}
function Get-Rows([string]$fetchXml) {
    # Read-only FetchXML query; returns the result table lines (header first) without pac's banner.
    $text = Invoke-Pac env fetch --xml $fetchXml
    if ($text -match '(?m)^Error:') { Stop-Deploy "query failed: $(($text -split "`n" | Where-Object { $_ -match '^Error:' }) -join ' ')" }
    @($text -split "`n" | Where-Object { $_.Trim() -and $_ -notmatch '^(Connected |Microsoft PowerPlatform|Version:|Online documentation|Feedback)' })
}
$guid = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
$moduleFetch = "<fetch><entity name='msprov_fnomodule'><attribute name='msprov_name'/><attribute name='modifiedon'/><attribute name='createdon'/><filter><condition attribute='msprov_name' operator='eq' value='$Model'/></filter></entity></fetch>"

$mode = if ($Execute) { 'EXECUTE' } else { 'DRY RUN (nothing will change; re-run with -Execute)' }
Write-Host "== Deploy-UnifiedPackage: $mode" -ForegroundColor Cyan

# --- 1. Package ----------------------------------------------------------------------------
Write-Step '1. Package'
if (-not $PackagePath) {
    $latest = Join-Path $OutputRoot 'latest.txt'
    if (-not (Test-Path $latest)) { Stop-Deploy "no build found ($latest). Run scripts\Build-UnifiedPackage.ps1 first, or pass -PackagePath." }
    $PackagePath = (Get-Content $latest -Raw).Trim()
}
if (-not (Test-Path $PackagePath)) { Stop-Deploy "package not found: $PackagePath" }
$summaryFile = Join-Path (Split-Path (Split-Path $PackagePath -Parent) -Parent) 'build-summary.json'
if (-not (Test-Path $summaryFile)) { Stop-Deploy "build-summary.json not found next to the package; only deploy packages built by Build-UnifiedPackage.ps1." }
$build = Get-Content $summaryFile -Raw | ConvertFrom-Json
if ($build.model -ne $Model) { Stop-Deploy "package is for model '$($build.model)', not '$Model'" }
if ($build.compileErrors -gt 0) { Stop-Deploy 'package was built with compile errors' }
$age = (Get-Date).ToUniversalTime() - ([DateTime]::Parse($build.builtAtUtc)).ToUniversalTime()
Write-Host "Package:  $PackagePath"
Write-Host "Built:    $($build.builtAtUtc) ($([int]$age.TotalMinutes) min ago) from $($build.sourceCommit)$(if ($build.uncommitted) { ' + uncommitted changes' })"
Write-Host "Contents: model $($build.model) ($($build.moduleZip)), SDK $($build.appVersion), $($build.packageType), DBSync $($build.dbSync)"
if ($build.uncommitted) { Write-Host 'WARNING: built from uncommitted changes.' -ForegroundColor Yellow }

# --- 2. Target environment -----------------------------------------------------------------
Write-Step '2. Target environment (pac active profile)'
$who = Invoke-Pac org who
$orgUrl = [regex]::Match($who, 'Org URL:\s*(\S+)').Groups[1].Value
$erpUrl = [regex]::Match($who, 'ERP URL:\s*(\S+)').Groups[1].Value
$erpVersion = [regex]::Match($who, 'ERP Version:\s*(\S+)').Groups[1].Value
$user = [regex]::Match($who, 'User Email:\s*(\S+)').Groups[1].Value
if (-not $orgUrl) { Stop-Deploy "could not read the active environment from 'pac org who' (pac auth create?)" }
Write-Host "Org URL:  $orgUrl"
Write-Host "ERP URL:  $erpUrl (version $erpVersion)"
Write-Host "User:     $user"
if ($orgUrl.TrimEnd('/') -ne $ExpectedEnvironmentUrl.TrimEnd('/')) { Stop-Deploy "active environment is $orgUrl, expected $ExpectedEnvironmentUrl. Select the intended development UDE with 'pac org select'." }
if ($erpVersion -and ([version]$build.appVersion -gt [version]$erpVersion)) { Stop-Deploy "package built against SDK $($build.appVersion), newer than the environment ($erpVersion)" }

# --- 3. Current registry state (read-only) -------------------------------------------------
Write-Step '3. Module registry before deploy (read-only)'
$before = Get-Rows $moduleFetch
$before | ForEach-Object { Write-Host "  $_" }
$beforeCount = @($before | Where-Object { $_ -match $guid }).Count
Write-Host "msprov_fnomodule rows for '$Model': $beforeCount"

$syncText = if ($build.dbSync -eq 'None') { 'no DB sync; sync separately if tables, fields, indexes, views or entities changed' } else { "a $($build.dbSync) DB sync" }
if (-not $Execute) {
    Write-Host "`nDry run only. This deploy replaces model $Model on $erpUrl with $syncText." -ForegroundColor Yellow
    Write-Host 'After reviewing the target and package, run again with the same arguments and -Execute.' -ForegroundColor Yellow
    exit 0
}

# --- 4. Deploy -----------------------------------------------------------------------------
Write-Step '4. pac package deploy'
$runDir = Split-Path (Split-Path $PackagePath -Parent) -Parent
$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
$consoleLog = Join-Path $runDir "deploy-$stamp.console.log"
$pacLog = Join-Path $runDir "deploy-$stamp.pac.log"
$startUtc = (Get-Date).ToUniversalTime()
Write-Host "Started $($startUtc.ToString('HH:mm:ss')) UTC. Log: $consoleLog"
$ErrorActionPreference = 'Continue'
& pac package deploy --package $PackagePath --logFile $pacLog --logConsole *> $consoleLog
$ErrorActionPreference = 'Stop'
$minutes = [math]::Round(((Get-Date).ToUniversalTime() - $startUtc).TotalMinutes, 1)
$console = Get-Content $consoleLog -Raw
$success = $console -match 'Result:SUCCESS'
$console -split "`n" | Where-Object { $_ -match 'Upload Finance and Operations Module .* - (Staging|Uploading Complete|Succeeded|Failed)|Result:|Package deployed|^Error:' } |
    ForEach-Object { Write-Host "  $($_.Trim())" }
if (-not $success) { Stop-Deploy "deploy did not report Result:SUCCESS after $minutes min. See $consoleLog. Fallback: deploy $Model from Visual Studio." }
Write-Host "Deploy succeeded in $minutes min." -ForegroundColor Green

# --- 5. Check the registry -----------------------------------------------------------------
Write-Step '5. Registry after deploy (read-only)'
$after = Get-Rows $moduleFetch
$after | ForEach-Object { Write-Host "  $_" }
$afterCount = @($after | Where-Object { $_ -match $guid }).Count
$packages = Get-Rows "<fetch><entity name='msprov_fnopackage'><attribute name='msprov_buildtype'/><attribute name='msprov_packagetype'/><attribute name='msprov_dbsyncoptions'/><attribute name='statuscode'/><attribute name='createdon'/><filter><condition attribute='createdon' operator='last-x-hours' value='2'/></filter><order attribute='createdon' descending='true'/></entity></fetch>"
Write-Host 'msprov_fnopackage, last 2 hours:'
$packages | ForEach-Object { Write-Host "  $_" }
if ($afterCount -ne 1) { Stop-Deploy "expected exactly 1 msprov_fnomodule row for '$Model', found $afterCount. Investigate the module registry before deploying again." }
# The newest record is this deploy (rows are ordered newest first).
$newest = $packages | Where-Object { $_ -match $guid } | Select-Object -First 1
if (-not $newest -or $newest -notmatch "\b$($build.packageType)\b" -or $newest -notmatch "\b$($build.dbSync)\b") {
    Write-Host "WARNING: the newest msprov_fnopackage record does not show $($build.packageType) / $($build.dbSync); check it before relying on this deploy." -ForegroundColor Yellow
}

Write-Host "`nDone: $Model deployed to $erpUrl in $minutes min ($($build.packageType), DB sync $($build.dbSync)); one registry row for $Model." -ForegroundColor Green
Write-Host 'Next: open FOOM in the development UDE and check the game.'
