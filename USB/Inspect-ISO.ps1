#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SourceIso,
    [ValidateSet('Home','Pro')][string]$Edition
)
$ErrorActionPreference='Stop'
$expected='96aad9e4b20b6e3f5fea40b981263e854f6c879472369d5ce8324aae1f6b7556'
$iso=Get-Item -LiteralPath $SourceIso
if ($iso.PSIsContainer -or ($iso.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $iso.Extension -ne '.iso') {throw 'Expected regular ISO file.'}
if ($iso.Length -ne 6032025600L) {throw 'Unexpected ISO size for supported Polish x64 v1 media.'}
Write-Host 'Checking SHA-256 and SHA-1 of local ISO...'
$sha256=(Get-FileHash -LiteralPath $iso.FullName -Algorithm SHA256).Hash
if ($sha256 -ne $expected) {throw 'ISO SHA-256 mismatch.'}
$sha1=(Get-FileHash -LiteralPath $iso.FullName -Algorithm SHA1).Hash
$attached=$false
try {
    if ((Get-DiskImage -ImagePath $iso.FullName).Attached) {throw 'Dismount the ISO first.'}
    Mount-DiskImage -ImagePath $iso.FullName -Access ReadOnly | Out-Null
    $attached=$true
    $vols=@(Get-DiskImage -ImagePath $iso.FullName | Get-Volume | Where-Object DriveLetter)
    if ($vols.Count -ne 1) {throw 'Expected one ISO volume.'}
    $root=$vols[0].DriveLetter+':\'
    foreach ($rel in @('setup.exe','sources\boot.wim','efi\boot\bootx64.efi')) {
        if (-not (Test-Path -LiteralPath (Join-Path $root $rel) -PathType Leaf)) {throw "Missing file: $rel"}
    }
    $images=@('install.wim','install.esd' | ForEach-Object {Join-Path $root "sources\$_"} | Where-Object {Test-Path -LiteralPath $_ -PathType Leaf})
    if ($images.Count -ne 1) {throw 'Expected exactly one install.wim or install.esd.'}
    $inventory=@(Get-WindowsImage -ImagePath $images[0] | ForEach-Object {
        $d=Get-WindowsImage -ImagePath $images[0] -Index $_.ImageIndex
        $kind=switch ([string]$d.EditionId) {'Core' {'Home'} 'Professional' {'Pro'} default {'Other'}}
        [pscustomobject]@{
            index=[int]$d.ImageIndex
            name=[string]$d.ImageName
            editionId=[string]$d.EditionId
            edition=$kind
            architecture=[string]$d.Architecture
            imageVersion=[string]$d.Version
            supported=($kind -in @('Home','Pro') -and [string]$d.Architecture -in @('9','x64','amd64'))
        }
    })
    $eligible=@($inventory | Where-Object supported)
    $inventory | Format-Table index,name,editionId,architecture,imageVersion,supported | Out-Host
    $selected=$null
    if ($Edition) {
        $matches=@($eligible | Where-Object edition -eq $Edition)
        if ($matches.Count -ne 1) {throw "Expected exactly one supported $Edition image."}
        $selected=$matches[0]
    }
    if (-not $eligible.Count) {throw 'No supported Home or Pro x64 image found.'}
    [pscustomobject]@{
        schema=1
        source=$iso.FullName
        sourceBytes=$iso.Length
        sha256=$sha256
        sha1Legacy=$sha1
        imageFile=[IO.Path]::GetFileName($images[0])
        selected=$selected
        images=$inventory
        offlineBuildVerified=$false
        inspectionOnly=$true
    } | ConvertTo-Json -Depth 5
    Write-Host 'Inspection complete. No Windows image or USB files modified. Image version is metadata only; offline registry build verification is required before servicing.'
} finally {
    if ($attached) {Dismount-DiskImage -ImagePath $iso.FullName -ErrorAction Continue | Out-Null}
}
