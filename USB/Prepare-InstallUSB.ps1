#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory=$true)][string]$SourceIso,
    [ValidatePattern('^[A-Za-z]$')][string]$DriveLetter,
    [string]$BuildReport,
    [switch]$Apply,
    [switch]$PassThru
)
$ErrorActionPreference='Stop'
# Stock media or an explicitly selected, locally built candidate WIM. No optimization deployment yet.
# No Clear-Disk, Remove-Partition, Format-Volume, diskpart or unattended disk wipe.
$expected='96aad9e4b20b6e3f5fea40b981263e854f6c879472369d5ce8324aae1f6b7556'
$iso=Get-Item -LiteralPath $SourceIso
if ($iso.PSIsContainer -or ($iso.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $iso.Extension -ne '.iso') {throw 'Expected regular ISO file.'}
Write-Host 'Verifying original Polish Windows 10 22H2 x64 ISO...'
if ((Get-FileHash -LiteralPath $iso.FullName -Algorithm SHA256).Hash -ne $expected) {throw 'ISO SHA-256 differs from the currently supported Microsoft Polish x64 image.'}
$candidate=$null
$report=$null
$requiredBytes=$iso.Length+128MB
if ($BuildReport) {
    $reportFile=Get-Item -LiteralPath $BuildReport
    if ($reportFile.PSIsContainer -or ($reportFile.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $reportFile.Name -ne 'BUILD-REPORT.json' -or $reportFile.Length -gt 1MB) {throw 'Expected regular BUILD-REPORT.json from the local builder.'}
    $report=Get-Content -LiteralPath $reportFile.FullName -Raw | ConvertFrom-Json
    if ($report.schema -ne 1 -or $report.sourceSha256 -ne $expected -or $report.outputIndex -ne 1 -or $report.edition -notin @('Home','Pro') -or $report.offlineBuild -ne '19045' -or $report.displayVersion -ne '22H2' -or $report.image -cne 'install.wim' -or $report.imageSha256 -notmatch '^[0-9a-fA-F]{64}$') {throw 'Invalid or incompatible build report.'}
    $candidate=Get-Item -LiteralPath (Join-Path $reportFile.DirectoryName 'install.wim')
    if ($candidate.PSIsContainer -or ($candidate.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $candidate.Length -le 0 -or $candidate.Length -ne $report.imageBytes) {throw 'Candidate WIM size or file type mismatch.'}
    if ((Get-FileHash -LiteralPath $candidate.FullName -Algorithm SHA256).Hash -ne $report.imageSha256) {throw 'Candidate WIM hash mismatch.'}
    $indexes=@(Get-WindowsImage -ImagePath $candidate.FullName)
    if ($indexes.Count -ne 1 -or $indexes[0].ImageIndex -ne 1) {throw 'Expected single-edition candidate WIM.'}
    $detail=Get-WindowsImage -ImagePath $candidate.FullName -Index 1
    $editionId=if ($report.edition -eq 'Home') {'Core'} else {'Professional'}
    if ($detail.EditionId -ne $editionId -or [string]$detail.Architecture -notin @('9','x64','amd64')) {throw 'Candidate edition or architecture mismatch.'}
    # Conservative estimate includes original ISO plus candidate even though original install image is excluded.
    $requiredBytes+=$candidate.Length
    Write-Warning 'Experimental candidate. Build report is local and unsigned; hash checks consistency, not authenticity. Use your own trusted build only. Boot and final servicing are unverified.'
}
function Get-SafeUsb([string]$Letter) {
    $part=Get-Partition -DriveLetter $Letter -ErrorAction Stop
    $disk=Get-Disk -Number $part.DiskNumber
    $vol=Get-Volume -DriveLetter $Letter
    if ($disk.BusType -ne 'USB' -or $disk.IsBoot -or $disk.IsSystem -or $part.IsBoot -or $part.IsSystem -or $disk.IsReadOnly -or $disk.IsOffline) {throw 'Target must be a non-system, writable USB disk.'}
    if ($vol.FileSystem -ne 'FAT32') {throw 'Prepare an empty FAT32 USB partition manually first.'}
    $root=$Letter+':\'
    if ($iso.FullName.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)) {throw 'Source ISO cannot be on the target USB.'}
    if ($candidate -and $candidate.FullName.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)) {throw 'Candidate WIM cannot be on the target USB.'}
    $existing=@(Get-ChildItem -LiteralPath $root -Force | Where-Object {$_.Name -notin @('System Volume Information','$RECYCLE.BIN')})
    if ($existing.Count) {throw 'USB partition is not empty. No existing files will be overwritten.'}
    if ($vol.SizeRemaining -lt $requiredBytes) {throw 'USB does not have enough free space.'}
    if (-not $disk.UniqueId) {throw 'USB disk has no stable identifier.'}
    [pscustomobject]@{root=$root;number=$disk.Number;id=$disk.UniqueId;model=$disk.FriendlyName;size=$disk.Size;partition=$part.PartitionNumber}
}
function Assert-SameUsb($Target,[string]$Letter) {
    $p=Get-Partition -DriveLetter $Letter -ErrorAction Stop
    $d=Get-Disk -Number $p.DiskNumber
    $v=Get-Volume -DriveLetter $Letter
    if ($d.UniqueId -ne $Target.id -or $d.Number -ne $Target.number -or $p.PartitionNumber -ne $Target.partition -or $d.BusType -ne 'USB' -or $d.IsBoot -or $d.IsSystem -or $p.IsBoot -or $p.IsSystem -or $d.IsReadOnly -or $d.IsOffline -or $v.FileSystem -ne 'FAT32') {throw 'USB identity or state changed. Aborting.'}
}
Get-Disk | Where-Object {$_.BusType -eq 'USB' -and -not $_.IsBoot -and -not $_.IsSystem} | Format-Table Number,FriendlyName,Size,UniqueId
Get-Volume | Where-Object DriveLetter | Format-Table DriveLetter,FileSystemLabel,FileSystem,SizeRemaining
if (-not $DriveLetter) {
    $DriveLetter=Read-Host 'Enter the letter of the EMPTY FAT32 USB partition (e.g. E)'
    if ($DriveLetter -notmatch '^[A-Za-z]$') {throw 'Invalid drive letter.'}
}
$target=Get-SafeUsb $DriveLetter
$target | Format-List
if (-not $Apply) {Write-Host 'Preview only. No USB writes. Repeat with Apply to prepare selected Windows media.';return}
if ($candidate -and (Read-Host 'Type TEST CANDIDATE to acknowledge the unbooted, locally built image') -cne 'TEST CANDIDATE') {throw 'Cancelled.'}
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
    $imagePath=if ($candidate) {$candidate.FullName} else {$images[0]}
    $oversize=@(Get-ChildItem -LiteralPath $source -File -Recurse -Force | Where-Object {$_.Length -ge 4GB -and (-not $candidate -or $_.FullName -ne $images[0])})
    $split=$false
    if ($oversize.Count) {
        if ($oversize.Count -ne 1 -or $oversize[0].FullName -ne $images[0] -or $oversize[0].Extension -ne '.wim') {throw 'Unsupported FAT32 file size; oversized ESD or non-WIM file needs separate media preparation.'}
        $split=$true
    }
    if ($candidate) {
        $split=$candidate.Length -ge 4GB
        if ((Get-FileHash -LiteralPath $candidate.FullName -Algorithm SHA256).Hash -ne $report.imageSha256) {throw 'Candidate changed before copy.'}
    }
    $current=Get-SafeUsb $DriveLetter
    if ($current.id -ne $target.id -or $current.number -ne $target.number -or $current.partition -ne $target.partition) {throw 'USB identity changed. Aborting.'}
    $args=@($source,$target.root,'/E','/COPY:DAT','/DCOPY:DAT','/R:1','/W:1','/XJ')
    if ($candidate) {$args+=@('/XF','install.wim','install.esd')} elseif ($split) {$args+=@('/XF','install.wim')}
    & "$env:SystemRoot\System32\robocopy.exe" @args | Out-Host
    if ($LASTEXITCODE -ge 8) {throw "Copy failed ($LASTEXITCODE). USB may contain incomplete files."}
    Assert-SameUsb $target $DriveLetter
    if ($split) {
        & "$env:SystemRoot\System32\dism.exe" '/Split-Image' "/ImageFile:$imagePath" "/SWMFile:$($target.root)sources\install.swm" '/FileSize:3800' '/CheckIntegrity' | Out-Host
        if ($LASTEXITCODE -ne 0) {throw 'WIM split failed.'}
    }
    if ($candidate -and -not $split) {
        Copy-Item -LiteralPath $imagePath -Destination (Join-Path $target.root 'sources\install.wim') -ErrorAction Stop
    }
    foreach ($rel in @('setup.exe','sources\boot.wim','efi\boot\bootx64.efi')) {
        $a=Join-Path $source $rel;$b=Join-Path $target.root $rel
        if ((Get-FileHash -LiteralPath $a -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $b -Algorithm SHA256).Hash) {throw "USB copy mismatch: $rel"}
    }
    if ($split) {
        $segments=@(Get-ChildItem -LiteralPath (Join-Path $target.root 'sources') -Filter 'install*.swm' -File)
        if (-not (Test-Path -LiteralPath (Join-Path $target.root 'sources\install.swm') -PathType Leaf) -or -not $segments.Count -or @($segments | Where-Object {$_.Length -le 0 -or $_.Length -ge 4GB}).Count) {throw 'Invalid split image files.'}
    } else {
        $destination=Join-Path $target.root ('sources\'+[IO.Path]::GetFileName($imagePath))
        if ((Get-FileHash -LiteralPath $imagePath -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash) {throw 'Install image copy mismatch.'}
    }
    Assert-SameUsb $target $DriveLetter
    if ($candidate -and (Get-FileHash -LiteralPath $candidate.FullName -Algorithm SHA256).Hash -ne $report.imageSha256) {throw 'Candidate changed during copy.'}
    Assert-SameUsb $target $DriveLetter
    $guideSource=Join-Path $PSScriptRoot 'WinPE'
    $guideTarget=Join-Path $target.root 'OsamkaOS\WinPE'
    if (Test-Path -LiteralPath (Join-Path $target.root 'OsamkaOS')) {throw 'Unexpected existing OsamkaOS directory on USB.'}
    foreach ($name in @('Inspect-Disks.cmd','List-Disks.txt','README.txt')) {
        if (-not (Test-Path -LiteralPath (Join-Path $guideSource $name) -PathType Leaf)) {throw "Missing WinPE helper: $name"}
    }
    New-Item -ItemType Directory -Path $guideTarget -Force | Out-Null
    foreach ($name in @('Inspect-Disks.cmd','List-Disks.txt','README.txt')) {
        Assert-SameUsb $target $DriveLetter
        Copy-Item -LiteralPath (Join-Path $guideSource $name) -Destination (Join-Path $guideTarget $name)
    }
    Assert-SameUsb $target $DriveLetter
    Set-Volume -DriveLetter $DriveLetter -NewFileSystemLabel 'ESD-USB' -ErrorAction Stop
    if ($candidate) {
        $outputImages=@(Get-ChildItem -LiteralPath (Join-Path $target.root 'sources') -File | Where-Object {$_.Name -match '^install(\d+)?\.(wim|esd|swm)$'})
        $receipt=[pscustomobject]@{
            schema=1
            edition=$report.edition
            candidateSha256=$report.imageSha256
            updatesSubmitted=$report.updatesSubmitted
            split=$split
            files=@($outputImages | ForEach-Object {[pscustomobject]@{name=$_.Name;bytes=$_.Length;sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash}})
            bootVerified=$false
            finalBuildVerified=$false
        }
        Assert-SameUsb $target $DriveLetter
        $receipt | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $target.root 'OSAMKA-USB-REPORT.json') -Encoding UTF8
        Write-Host 'Experimental candidate copied to ESD-USB. Split hashes are a receipt, not proof of bootability. Check the build report for first-logon configuration.'
    } else {
        Write-Host 'Original Windows installation files copied to USB. UEFI boot and installation must still be tested. No OsamkaOS optimization or update integration performed.'
    }
    Write-Host 'Restart manually, boot from USB, and select the intended internal target disk in Windows Setup. Never delete partitions on unrelated disks.'
    if ($PassThru) {[pscustomobject]@{completed=$true;target=$target.root;candidate=[bool]$candidate;bootVerified=$false}}
} finally {
    if ($attached) {Dismount-DiskImage -ImagePath $iso.FullName -ErrorAction Continue | Out-Null}
}
