#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory=$true)][string]$SourceIso,
    [ValidatePattern('^[A-Za-z]$')][string]$DriveLetter,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
# Milestone: prepare a verified original Windows installation USB, not a modified OS.
# No Clear-Disk, Remove-Partition, Format-Volume, diskpart or unattended disk wipe.
$expected='96aad9e4b20b6e3f5fea40b981263e854f6c879472369d5ce8324aae1f6b7556'
$iso=Get-Item -LiteralPath $SourceIso
if ($iso.PSIsContainer -or ($iso.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $iso.Extension -ne '.iso') {throw 'Expected regular ISO file.'}
Write-Host 'Verifying original Polish Windows 10 22H2 x64 ISO...'
if ((Get-FileHash -LiteralPath $iso.FullName -Algorithm SHA256).Hash -ne $expected) {throw 'ISO SHA-256 differs from the currently supported Microsoft Polish x64 image.'}
function Get-SafeUsb([string]$Letter) {
    $part=Get-Partition -DriveLetter $Letter -ErrorAction Stop
    $disk=Get-Disk -Number $part.DiskNumber
    $vol=Get-Volume -DriveLetter $Letter
    if ($disk.BusType -ne 'USB' -or $disk.IsBoot -or $disk.IsSystem -or $part.IsBoot -or $part.IsSystem -or $disk.IsReadOnly -or $disk.IsOffline) {throw 'Target must be a non-system, writable USB disk.'}
    if ($vol.FileSystem -ne 'FAT32') {throw 'Prepare an empty FAT32 USB partition manually first.'}
    $root=$Letter+':\'
    if ($iso.FullName.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)) {throw 'Source ISO cannot be on the target USB.'}
    $existing=@(Get-ChildItem -LiteralPath $root -Force | Where-Object {$_.Name -notin @('System Volume Information','$RECYCLE.BIN')})
    if ($existing.Count) {throw 'USB partition is not empty. No existing files will be overwritten.'}
    if ($vol.SizeRemaining -lt ($iso.Length+128MB)) {throw 'USB does not have enough free space.'}
    if (-not $disk.UniqueId) {throw 'USB disk has no stable identifier.'}
    [pscustomobject]@{root=$root;number=$disk.Number;id=$disk.UniqueId;model=$disk.FriendlyName;size=$disk.Size;partition=$part.PartitionNumber}
}
Get-Disk | Where-Object {$_.BusType -eq 'USB' -and -not $_.IsBoot -and -not $_.IsSystem} | Format-Table Number,FriendlyName,Size,UniqueId
Get-Volume | Where-Object DriveLetter | Format-Table DriveLetter,FileSystemLabel,FileSystem,SizeRemaining
if (-not $DriveLetter) {
    $DriveLetter=Read-Host 'Enter the letter of the EMPTY FAT32 USB partition (e.g. E)'
    if ($DriveLetter -notmatch '^[A-Za-z]$') {throw 'Invalid drive letter.'}
}
$target=Get-SafeUsb $DriveLetter
$target | Format-List
if (-not $Apply) {Write-Host 'Preview only. No USB writes. Repeat with Apply to prepare stock Windows media.';return}
if (-not $PSCmdlet.ShouldProcess("$($target.root) $($target.model) disk $($target.number)",'Copy verified Windows media to empty USB; no disk formatting')) {return}
if ((Read-Host "Type COPY $($target.root) to confirm") -cne "COPY $($target.root)") {throw 'Cancelled.'}
$attached=$false
try {
    if ((Get-DiskImage -ImagePath $iso.FullName).Attached) {throw 'Dismount the ISO first.'}
    Mount-DiskImage -ImagePath $iso.FullName -Access ReadOnly | Out-Null
    $attached=$true
    $vols=@(Get-DiskImage -ImagePath $iso.FullName | Get-Volume | Where-Object DriveLetter)
    if ($vols.Count -ne 1) {throw 'Expected one ISO volume.'}
    $source=$vols[0].DriveLetter+':\'
    foreach ($rel in @('setup.exe','sources\boot.wim','efi\boot\bootx64.efi')) {
        if (-not (Test-Path -LiteralPath (Join-Path $source $rel) -PathType Leaf)) {throw "Missing source file: $rel"}
    }
    $images=@('install.wim','install.esd' | ForEach-Object {Join-Path $source "sources\$_"} | Where-Object {Test-Path -LiteralPath $_ -PathType Leaf})
    if ($images.Count -ne 1) {throw 'Expected exactly one install.wim or install.esd.'}
    $oversize=@(Get-ChildItem -LiteralPath $source -File -Recurse -Force | Where-Object Length -ge 4GB)
    $split=$false
    if ($oversize.Count) {
        if ($oversize.Count -ne 1 -or $oversize[0].FullName -ne $images[0] -or $oversize[0].Extension -ne '.wim') {throw 'Unsupported FAT32 file size; oversized ESD or non-WIM file needs separate media preparation.'}
        $split=$true
    }
    $current=Get-SafeUsb $DriveLetter
    if ($current.id -ne $target.id -or $current.number -ne $target.number -or $current.partition -ne $target.partition) {throw 'USB identity changed. Aborting.'}
    $args=@($source,$target.root,'/E','/COPY:DAT','/DCOPY:DAT','/R:1','/W:1','/XJ')
    if ($split) {$args+=@('/XF','install.wim')}
    & "$env:SystemRoot\System32\robocopy.exe" @args
    if ($LASTEXITCODE -ge 8) {throw "Copy failed ($LASTEXITCODE). USB may contain incomplete files."}
    if ($split) {
        & "$env:SystemRoot\System32\dism.exe" '/Split-Image' "/ImageFile:$($images[0])" "/SWMFile:$($target.root)sources\install.swm" '/FileSize:3800' '/CheckIntegrity'
        if ($LASTEXITCODE -ne 0) {throw 'WIM split failed.'}
    }
    foreach ($rel in @('setup.exe','sources\boot.wim','efi\boot\bootx64.efi')) {
        $a=Join-Path $source $rel;$b=Join-Path $target.root $rel
        if ((Get-FileHash -LiteralPath $a -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $b -Algorithm SHA256).Hash) {throw "USB copy mismatch: $rel"}
    }
    if ($split) {
        if (-not (Test-Path -LiteralPath (Join-Path $target.root 'sources\install.swm'))) {throw 'Split image missing.'}
    } else {
        $destination=Join-Path $target.root ('sources\'+[IO.Path]::GetFileName($images[0]))
        if ((Get-FileHash -LiteralPath $images[0] -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash) {throw 'Install image copy mismatch.'}
    }
    $endPart=Get-Partition -DriveLetter $DriveLetter
    $endDisk=Get-Disk -Number $endPart.DiskNumber
    if ($endDisk.UniqueId -ne $target.id -or $endDisk.IsBoot -or $endDisk.IsSystem -or $endPart.PartitionNumber -ne $target.partition) {throw 'USB identity changed after copy.'}
    Set-Volume -DriveLetter $DriveLetter -NewFileSystemLabel 'ESD-USB' -ErrorAction Stop
    Write-Host 'Original Windows installation files copied to USB. UEFI boot and installation must still be tested. No OsamkaOS optimization or update integration performed.'
    Write-Host 'Restart manually, boot from USB, and select the intended internal target disk in Windows Setup. Never delete partitions on unrelated disks.'
} finally {
    if ($attached) {Dismount-DiskImage -ImagePath $iso.FullName -ErrorAction Continue | Out-Null}
}
