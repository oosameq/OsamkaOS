#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory=$true)][string]$MountPath,
    [Parameter(Mandatory=$true)][string]$PackagePlan,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
Import-Module Dism -ErrorAction Stop
$mount=(Get-Item -LiteralPath $MountPath -ErrorAction Stop).FullName.TrimEnd('\')
if ($mount -eq [IO.Path]::GetPathRoot($mount).TrimEnd('\') -or $mount -eq (Split-Path $env:SystemRoot -Parent).TrimEnd('\')) {throw 'Never service the live Windows installation.'}
$matching=@(Get-WindowsImage -Mounted | Where-Object {$_.Path.TrimEnd('\') -eq $mount -and $_.MountStatus -eq 'Ok' -and $_.MountMode -eq 'ReadWrite'})
if ($matching.Count -ne 1) {throw 'Select a healthy writable DISM mount owned by the image builder.'}
$metadata=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'windows10-22h2-x64.json') -Raw | ConvertFrom-Json
$planFile=Get-Item -LiteralPath $PackagePlan
$plan=Get-Content -LiteralPath $planFile.FullName -Raw | ConvertFrom-Json
if ($plan.schema -ne 1 -or $plan.targetBuild -ne $metadata.targetBuild -or -not $plan.packages) {throw 'Invalid or stale package plan.'}
# Local trusted hashes must come from an independently verified source. DISM performs
# package applicability and servicing trust validation; do not use IgnoreCheck.
$allowed=@('KB5031539','KB5062554','KB5143583','KB5137288','KB5137285')
$packages=@()
foreach ($entry in $plan.packages) {
    if ($entry.kb -notin $allowed -or $entry.sha256 -notmatch '^[a-fA-F0-9]{64}$') {throw 'Unexpected KB or missing trusted SHA-256.'}
    if ([IO.Path]::GetFileName([string]$entry.file) -ne [string]$entry.file) {throw 'Use package filenames next to the plan, not arbitrary paths.'}
    $file=Get-Item -LiteralPath (Join-Path $planFile.DirectoryName $entry.file)
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Extension -notin @('.msu','.cab')) {throw 'Expected regular MSU/CAB.'}
    if ((Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne $entry.sha256) {throw "Hash mismatch: $($entry.kb)"}
    $packages+= [pscustomobject]@{kb=$entry.kb;path=$file.FullName;sha256=$entry.sha256}
}
if (@($packages | Where-Object kb -eq $metadata.securityQuality.kb).Count -ne 1) {throw 'Plan must include exactly one current LCU.'}
if (@($packages | Where-Object {$_.kb -in @('KB5137288','KB5137285')}).Count -ne 1) {throw 'Choose exactly one applicable .NET package.'}
$order=@{'KB5031539'=0;'KB5062554'=1;'KB5143583'=2;'KB5137288'=3;'KB5137285'=3}
$seen=@{};$last=-1
foreach ($p in $packages) {
    if ($seen.ContainsKey($p.kb) -or $order[$p.kb] -lt $last) {throw 'Duplicate or out-of-order package.'}
    $seen[$p.kb]=$true;$last=$order[$p.kb]
}
$packages | Select-Object kb,path | Format-Table -AutoSize
if (-not $Apply) {Write-Host 'Preview only. No packages installed.';return}
if (-not $PSCmdlet.ShouldProcess($mount,'Apply verified local package plan to offline image')) {return}
# Validate the actual offline OS, not the live registry.
$hive='OsamkaOffline_'+[Guid]::NewGuid().ToString('N')
& "$env:SystemRoot\System32\reg.exe" load "HKLM\$hive" (Join-Path $mount 'Windows\System32\config\SOFTWARE') | Out-Null
if ($LASTEXITCODE -ne 0) {throw 'Cannot load offline SOFTWARE hive.'}
try {
    $key=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("$hive\Microsoft\Windows NT\CurrentVersion")
    if (-not $key) {throw 'Missing Windows version key.'}
    try {
        if ([string]$key.GetValue('CurrentBuildNumber') -ne '19045' -or [string]$key.GetValue('DisplayVersion') -ne '22H2') {throw 'Expected Windows 10 22H2.'}
    } finally {$key.Dispose()}
} finally {
    & "$env:SystemRoot\System32\reg.exe" unload "HKLM\$hive" | Out-Null
    if ($LASTEXITCODE -ne 0) {throw 'Cannot unload offline registry.'}
}
foreach ($p in $packages) {
    if ((Get-FileHash -LiteralPath $p.path -Algorithm SHA256).Hash -ne $p.sha256) {throw "Package changed: $($p.kb)"}
    Write-Host "Applying $($p.kb)"
    Add-WindowsPackage -Path $mount -PackagePath $p.path -ErrorAction Stop | Out-Null
}
Get-WindowsPackage -Path $mount | Select-Object PackageName,PackageState,ReleaseType
Write-Host 'Packages submitted. Do not claim final build until boot, servicing and reboot are verified. Caller owns commit/discard.'
