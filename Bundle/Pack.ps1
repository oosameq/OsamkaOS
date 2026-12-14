#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$PackageDirectory,[Parameter(Mandatory=$true)][string]$GeneratedDirectory)
$ErrorActionPreference='Stop'
$root=(Get-Item -LiteralPath $PackageDirectory).FullName
if (-not (Test-Path -LiteralPath (Join-Path $root 'OsamkaOS.exe') -PathType Leaf) -or -not (Test-Path -LiteralPath (Join-Path $root 'OsamkaOSControl.exe') -PathType Leaf)) {throw 'Incomplete package.'}
if (Test-Path -LiteralPath $GeneratedDirectory) {throw 'Generated directory must not exist.'}
New-Item -ItemType Directory -Path $GeneratedDirectory | Out-Null
$out=(Get-Item -LiteralPath $GeneratedDirectory).FullName
$entries=@(Get-ChildItem -LiteralPath $root -File -Recurse | Sort-Object FullName)
if ($entries.Count -gt 220 -or ($entries | Measure-Object Length -Sum).Sum -gt 20MB) {throw 'Bundle too large.'}
$rc=@()
$header=@('#pragma once','struct Entry { unsigned short id; const wchar_t* path; const wchar_t* sha256; };','inline constexpr Entry payload[] = {')
$id=1000
foreach ($f in $entries) {
    $relative=$f.FullName.Substring($root.Length+1).Replace('\','/')
    if ($relative -notmatch '^(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.(?:exe|ps1|json|txt|cmd|jpg|md)$' -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $f.Length -le 0 -or $f.Length -gt 4MB) {throw "Invalid entry: $relative"}
    # Resource compiler paths use forward slashes; each resource holds original bytes.
    $path=$f.FullName.Replace('\','/')
    if ($path.Contains('"')) {throw 'Invalid resource source path.'}
    $rc+=('{0} RCDATA "{1}"' -f $id,$path)
    $hash=(Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
    $header+=('  {{{0}, L"{1}", L"{2}"}},' -f $id,$relative,$hash)
    $id++
}
$header+='};'
$rc | Set-Content -LiteralPath (Join-Path $out 'payload.rc') -Encoding ASCII
$header | Set-Content -LiteralPath (Join-Path $out 'payload.h') -Encoding ASCII
Write-Host "Embedded resources: $($entries.Count)"
