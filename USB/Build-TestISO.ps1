#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory=$true)][string]$SourceIso,
    [Parameter(Mandatory=$true)][string]$BuildReport,
    [Parameter(Mandatory=$true)][string]$OutputDirectory,
    [Parameter(Mandatory=$true)][string]$Oscdimg,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
# Build an independent test ISO; do not write to physical disks or the source ISO.
function RegularFile([string]$Path) {
    $f=Get-Item -LiteralPath $Path
    if ($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Expected regular file.'}
    $f
}
$source=RegularFile $SourceIso
$expected='96aad9e4b20b6e3f5fea40b981263e854f6c879472369d5ce8324aae1f6b7556'
if ($source.Length -ne 6032025600L -or (Get-FileHash -LiteralPath $source.FullName -Algorithm SHA256).Hash -ne $expected) {throw 'Original ISO mismatch.'}
$receipt=RegularFile $BuildReport
if ($receipt.Name -ne 'BUILD-REPORT.json' -or $receipt.Length -gt 1MB) {throw 'Expected trusted local BUILD-REPORT.json.'}
$r=Get-Content -LiteralPath $receipt.FullName -Raw | ConvertFrom-Json
if ($r.schema -ne 1 -or $r.sourceSha256 -ne $expected -or $r.image -ne 'install.wim' -or $r.outputIndex -ne 1 -or $r.edition -notin @('Home','Pro') -or $r.offlineBuild -ne '19045' -or $r.displayVersion -ne '22H2' -or $r.imageSha256 -notmatch '^[A-Fa-f0-9]{64}$') {throw 'Unexpected build receipt.'}
$wim=RegularFile (Join-Path $receipt.DirectoryName 'install.wim')
if ($wim.Length -ne $r.imageBytes -or (Get-FileHash -LiteralPath $wim.FullName -Algorithm SHA256).Hash -ne $r.imageSha256) {throw 'Candidate WIM mismatch.'}
$tool=RegularFile $Oscdimg
$sig=Get-AuthenticodeSignature -LiteralPath $tool.FullName
if ($tool.Name -ne 'oscdimg.exe' -or $sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch '(^|,\s*)O=Microsoft Corporation(,|$)') {throw 'Use Microsoft-signed Oscdimg from Windows ADK.'}
$parent=Get-Item -LiteralPath $OutputDirectory
if (-not $parent.PSIsContainer -or $parent.FullName -notmatch '^[A-Za-z]:\\') {throw 'Expected local NTFS directory.'}
for ($p=$parent;$null -ne $p;$p=$p.Parent) {if ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Reparse path not accepted.'}}
$letter=$parent.FullName.Substring(0,1)
$v=Get-Volume -DriveLetter $letter
$d=Get-Disk -Number (Get-Partition -DriveLetter $letter).DiskNumber
if ($v.FileSystem -ne 'NTFS' -or $d.BusType -eq 'USB' -or $d.IsOffline -or $d.IsReadOnly -or $v.SizeRemaining -lt (2*($source.Length+$wim.Length)+2GB)) {throw 'Insufficient free space on local writable NTFS disk.'}
$work=Join-Path $parent.FullName ('OsamkaOS-testiso-'+[Guid]::NewGuid().ToString('N'))
Write-Host "Candidate $($r.edition); output $work; for licensed private VM testing only."
if (-not $Apply) {Write-Host 'Preview only.';return}
if (-not $PSCmdlet.ShouldProcess($work,'Create independent UEFI test ISO')) {return}
if ((Read-Host 'Type TEST ISO') -cne 'TEST ISO') {throw 'Cancelled.'}
$media=Join-Path $work 'media'
New-Item -ItemType Directory -Path $media | Out-Null
$attached=$false
try {
    if ((Get-DiskImage -ImagePath $source.FullName).Attached) {throw 'Dismount original ISO first.'}
    Mount-DiskImage -ImagePath $source.FullName -Access ReadOnly | Out-Null
    $attached=$true
    $vols=@(Get-DiskImage -ImagePath $source.FullName | Get-Volume | Where-Object DriveLetter)
    if ($vols.Count -ne 1) {throw 'Expected one source ISO volume.'}
    $root=$vols[0].DriveLetter+':\'
    & "$env:SystemRoot\System32\robocopy.exe" $root $media /E /COPY:DAT /DCOPY:DAT /R:1 /W:1 /XJ /XF install.esd install.wim | Out-Host
    if ($LASTEXITCODE -ge 8) {throw 'Source copy failed.'}
    foreach ($rel in @('setup.exe','sources\boot.wim','efi\boot\bootx64.efi','efi\microsoft\boot\efisys.bin','boot\etfsboot.com')) {
        if ((Get-FileHash -LiteralPath (Join-Path $root $rel) -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath (Join-Path $media $rel) -Algorithm SHA256).Hash) {throw "Boot file mismatch: $rel"}
    }
    $targetWim=Join-Path $media 'sources\install.wim'
    Copy-Item -LiteralPath $wim.FullName -Destination $targetWim
    if ((Get-FileHash -LiteralPath $targetWim -Algorithm SHA256).Hash -ne $r.imageSha256) {throw 'Copied WIM mismatch.'}
    $candidate=Join-Path $work 'candidate.iso'
    # UDF supports WIM larger than FAT32's per-file limit.
    $boot='-bootdata:2#p0,e,b'+(Join-Path $media 'boot\etfsboot.com')+'#pEF,e,b'+(Join-Path $media 'efi\microsoft\boot\efisys.bin')
    & $tool.FullName '-m' '-o' '-u2' '-udfver102' $boot $media $candidate | Out-Host
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $candidate -PathType Leaf)) {throw 'Oscdimg failed.'}
    $out=Join-Path $work 'OsamkaOS-test.iso'
    Move-Item -LiteralPath $candidate -Destination $out
    [pscustomobject]@{schema=1;edition=$r.edition;candidateWimSha256=$r.imageSha256;isoSha256=(Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash;isoBytes=(Get-Item -LiteralPath $out).Length;bootVerified=$false;installationVerified=$false} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $work 'TEST-ISO-REPORT.json') -Encoding UTF8
    Write-Host "Test ISO: $out. Attach to a fresh VM with an empty virtual disk and Secure Boot enabled. No VM started."
} finally {
    if ($attached) {Dismount-DiskImage -ImagePath $source.FullName -ErrorAction Continue | Out-Null}
}
