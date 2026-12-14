#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$Destination)
$ErrorActionPreference='Stop'
# Generate a servicing plan from independently authenticated package hashes,
# not from the untrusted transfer receipt. No OS changes occur here.
$root=Get-Item -LiteralPath $Destination
if (-not $root.PSIsContainer -or $root.PSProvider.Name -ne 'FileSystem' -or $root.FullName -notmatch '^[A-Za-z]:\\') {throw 'Expected existing local output directory.'}
for ($p=$root;$null -ne $p;$p=$p.Parent) {if ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Reparse paths not accepted.'}}
$metadata=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'windows10-22h2-x64.json') -Raw | ConvertFrom-Json
Write-Host 'Prepare packages from Microsoft Update Catalog. Use independently verified SHA-256 values, not hashes copied from a download receipt.'
Write-Host 'https://www.catalog.update.microsoft.com/Search.aspx?q=KB5031539'
Write-Host 'https://www.catalog.update.microsoft.com/Search.aspx?q=KB5062554'
Write-Host $metadata.securityQuality.catalog
Write-Host $metadata.dotnetCatalog
Write-Host 'Review required servicing stack and .NET applicability against your offline image before selecting packages.'
$requested=@()
if ((Read-Host 'Include required older-image SSU KB5031539? Type YES') -ceq 'YES') {$requested+='KB5031539'}
if ((Read-Host 'Include prerequisite July 2025 LCU KB5062554? Type YES') -ceq 'YES') {$requested+='KB5062554'}
$requested+=$metadata.securityQuality.kb
$net=Read-Host 'Choose applicable .NET package: 48 for .NET 4.8 or 481 for .NET 4.8.1'
if ($net -notin @('48','481')) {throw 'Choose one applicable .NET baseline.'}
$requested+=if ($net -eq '48') {'KB5137288'} else {'KB5137285'}
$entries=@()
foreach ($kb in $requested) {
    $path=(Read-Host "Full path to official $kb x64 MSU/CAB").Trim().Trim('"')
    if (-not $path) {throw 'Package selection cancelled.'}
    $f=Get-Item -LiteralPath $path
    if ($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $f.Extension -notin @('.msu','.cab') -or $f.Length -le 0 -or $f.Name -notmatch [regex]::Escape($kb)) {throw "Unexpected file for $kb"}
    $digest=(Read-Host "Independently trusted SHA-256 for $kb").Trim()
    if ($digest -notmatch '^[a-fA-F0-9]{64}$' -or (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash -ne $digest) {throw "Missing or mismatched trusted SHA-256 for $kb"}
    $entries+=[pscustomobject]@{kb=$kb;source=$f.FullName;file=($kb.ToLowerInvariant()+$f.Extension.ToLowerInvariant());sha256=$digest.ToLowerInvariant()}
}
$entries | Format-Table kb,source,sha256 | Out-Host
if ((Read-Host 'Type PREPARE PLAN to copy verified packages') -cne 'PREPARE PLAN') {throw 'Cancelled.'}
$dir=Join-Path $root.FullName ('OsamkaOS-updates-'+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
foreach ($e in $entries) {
    $dest=Join-Path $dir $e.file
    Copy-Item -LiteralPath $e.source -Destination $dest
    if ((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -ne $e.sha256) {throw 'Package changed during copy.'}
}
$plan=Join-Path $dir 'PACKAGE-PLAN.json'
[pscustomobject]@{schema=1;targetBuild=$metadata.targetBuild;packages=@($entries | Select-Object kb,file,sha256)} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $plan -Encoding UTF8
Write-Host "Prepared local plan: $plan. DISM will still check package trust and applicability."
$plan
