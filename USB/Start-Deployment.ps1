#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SourceIso,
    [Parameter(Mandatory=$true)][ValidateSet('Home','Pro')][string]$Edition,
    [switch]$WithUpdates,
    [switch]$PrepareUsb,
    [switch]$WizardOptions,
    [switch]$DebloatApps,
    [switch]$RemoveXboxApps,
    [switch]$FirstLogon,
    [ValidatePattern('^(?:[0-9A-Fa-f]{4}){1,20}$')][string]$AccountHex
)
$ErrorActionPreference='Stop'
try {
Write-Host 'OsamkaOS - przygotowanie obrazu Windows'
Write-Host 'The original ISO and live Windows will not be modified.'
Write-Host "Edition: $Edition | Updates: $([bool]$WithUpdates) | USB: $([bool]$PrepareUsb)"
$defaultWork=Join-Path $env:SystemDrive 'OsamkaOS-Work'
$work=(Read-Host "Katalog roboczy NTFS, minimum 30 GiB (Enter = $defaultWork)").Trim().Trim('"')
if (-not $work) {
    $work=$defaultWork
    if (-not (Test-Path -LiteralPath $work)) {New-Item -ItemType Directory -Path $work | Out-Null}
}
if (-not $work) {throw 'Cancelled: no work directory.'}
$params=@{SourceIso=$SourceIso;Edition=$Edition;OutputDirectory=$work;Apply=$true;PassThru=$true}
if ($WithUpdates) {
    Write-Host 'Use a trusted local package plan with independently verified SHA-256 values.'
    Write-Host 'A download receipt is NOT a package plan. No automatic fallback to unpatched mode.'
    if ((Read-Host 'Type ESU to confirm applicable Windows 10 ESU entitlement') -cne 'ESU') {throw 'Cancelled: entitlement not confirmed.'}
    $plan=(Read-Host 'Full path to trusted servicing plan JSON, or type NEW to prepare one').Trim().Trim('"')
    if ($plan -ceq 'NEW') {
        $created=@(& (Join-Path (Split-Path $PSScriptRoot -Parent) 'Updates\New-PackagePlan.ps1') -Destination $work)
        if ($created.Count -ne 1 -or $created[0] -isnot [string]) {throw 'No trusted plan was prepared.'}
        $plan=$created[0]
    }
    if (-not $plan) {throw 'Cancelled: update integration selected but package plan missing.'}
    $params.PackagePlan=$plan
    $params.ConfirmEsuEntitlement=$true
}
if ($AccountHex) {
    $bytes=[byte[]]@(for ($i=0;$i -lt $AccountHex.Length;$i+=2) {[Convert]::ToByte($AccountHex.Substring($i,2),16)})
    $params.PreferredAccount=[Text.Encoding]::Unicode.GetString($bytes)
}
if ($WizardOptions) {
    if ($RemoveXboxApps -and -not $DebloatApps) {throw 'Xbox removal requires Appx cleanup.'}
    $params.DebloatApps=[bool]$DebloatApps
    $params.RemoveXboxApps=[bool]$RemoveXboxApps
    $params.FirstLogon=[bool]$FirstLogon
} else {
if ((Read-Host 'Type DEBLOAT to remove the listed optional provisioned apps, or Enter to keep them') -ceq 'DEBLOAT') {
    $params.DebloatApps=$true
    if ((Read-Host 'Type XBOX to also remove Xbox UI apps (may affect Game Pass and gaming overlays)') -ceq 'XBOX') {$params.RemoveXboxApps=$true}
}
if ((Read-Host 'Type FIRSTLOGON to include the optional one-time interactive optimizer, or Enter to skip') -ceq 'FIRSTLOGON') {$params.FirstLogon=$true}
}
if ((Read-Host 'Type BUILD to create a new candidate WIM') -cne 'BUILD') {throw 'Cancelled.'}
$reports=@(& (Join-Path $PSScriptRoot 'Build-InstallImage.ps1') @params -Confirm:$false)
if ($reports.Count -ne 1 -or $reports[0] -isnot [string] -or -not (Test-Path -LiteralPath $reports[0] -PathType Leaf)) {throw 'Build did not return a successful report. USB preparation not started.'}
$reportPath=$reports[0]
Write-Host "Build report: $reportPath"
if ($PrepareUsb) {
    Write-Host 'An empty FAT32 USB is required. Existing data will not be erased by this launcher.'
    $usbResult=@(& (Join-Path $PSScriptRoot 'Prepare-InstallUSB.ps1') -SourceIso $SourceIso -BuildReport $reportPath -Apply -PassThru)
    if ($usbResult.Count -ne 1 -or $usbResult[0].completed -ne $true) {throw 'USB preparation was cancelled or did not return completion. WIM build retained.'}
} else {
    Write-Host 'Build only: no USB writes requested.'
}
Write-Host 'Przygotowanie zakonczone. Sprawdz raporty. Rozruch i instalacja Windows nie zostaly jeszcze zweryfikowane.'
Write-Host "Raport: $reportPath"
exit 0
} catch {
    Write-Host ''
    Write-Host 'OSAMKAOS: przygotowanie przerwane.' -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Host $_.ScriptStackTrace
    Write-Host 'Nie uruchamiaj niekompletnego nosnika. Wroc do kreatora po zamknieciu konsoli.'
    $null=Read-Host 'Nacisnij Enter, aby wrocic do instalatora'
    exit 1
}
