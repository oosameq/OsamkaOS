#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [string]$PackageDirectory,
    [ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ManifestSha256,
    [string]$OutputDirectory,
    [ValidatePattern('^[0-9A-Fa-f]{40}$')][string]$PublisherThumbprint,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
# Install a new portable version side-by-side; never replace the active executable,
# installed Windows payload, or existing optimization reports.
if (-not $PackageDirectory) {$PackageDirectory=(Read-Host 'Path to extracted OsamkaOS release').Trim().Trim('"')}
if (-not $ManifestSha256) {$ManifestSha256=(Read-Host 'Trusted SHA-256 of RELEASE-MANIFEST.json from an independent release source').Trim()}
if ($ManifestSha256 -notmatch '^[0-9a-fA-F]{64}$') {throw 'Expected independently trusted manifest SHA-256.'}
if (-not $OutputDirectory) {$OutputDirectory=[Environment]::GetFolderPath('LocalApplicationData')}
function RegularDirectory([string]$Path) {
    $d=Get-Item -LiteralPath $Path
    if (-not $d.PSIsContainer -or $d.PSProvider.Name -ne 'FileSystem' -or $d.FullName -notmatch '^[A-Za-z]:\\') {throw 'Expected existing local directory.'}
    for ($p=$d;$null -ne $p;$p=$p.Parent) {
        if ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Reparse paths are not accepted.'}
    }
    $d.FullName
}
function RegularFile([string]$Path) {
    $f=Get-Item -LiteralPath $Path
    if ($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Expected regular file.'}
    [void](RegularDirectory $f.DirectoryName)
    $f
}
$source=RegularDirectory $PackageDirectory
$parent=RegularDirectory $OutputDirectory
$win=[Environment]::GetFolderPath('Windows').TrimEnd('\')
if ($parent -eq $win -or $parent.StartsWith($win+'\',[StringComparison]::OrdinalIgnoreCase)) {throw 'Portable update must not write inside Windows.'}
$manifest=RegularFile (Join-Path $source 'RELEASE-MANIFEST.json')
if ($manifest.Length -gt 256KB) {throw 'Manifest too large.'}
$raw=[IO.File]::ReadAllBytes($manifest.FullName)
if ($raw.Length -gt 256KB) {throw 'Manifest too large.'}
$sha=[Security.Cryptography.SHA256]::Create()
try {$digest=[BitConverter]::ToString($sha.ComputeHash($raw)).Replace('-','')} finally {$sha.Dispose()}
if ($digest -ne $ManifestSha256) {throw 'Manifest hash mismatch.'}
$m=[Text.Encoding]::UTF8.GetString($raw).TrimStart([char]0xFEFF) | ConvertFrom-Json
if ($m.schema -ne 1 -or $m.product -ne 'OsamkaOS' -or $m.architecture -ne 'x64' -or $m.version -notmatch '^\d{1,4}\.\d{1,4}\.\d{1,4}(-alpha\.\d{1,10})?$' -or $m.commit -notmatch '^[a-f0-9]{40}$') {throw 'Invalid release manifest.'}
if ($m.publisherThumbprint) {
    if (-not $PublisherThumbprint) {$PublisherThumbprint=(Read-Host 'Trusted publisher certificate thumbprint from independent source').Trim()}
    if ($PublisherThumbprint -notmatch '^[0-9A-Fa-f]{40}$' -or $m.publisherThumbprint -ne $PublisherThumbprint) {throw 'Publisher pin mismatch.'}
}
$verifyPublisher=[bool]$PublisherThumbprint
if ($verifyPublisher -and $m.publisherThumbprint -ne $PublisherThumbprint) {throw 'Expected signed release from pinned publisher.'}
function CheckPublisher($File) {
    if ($verifyPublisher -and [IO.Path]::GetExtension($File) -in @('.exe','.ps1')) {
        $sig=Get-AuthenticodeSignature -LiteralPath $File
        if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Thumbprint -ne $PublisherThumbprint -or -not $sig.TimeStamperCertificate) {throw "Invalid publisher signature: $File"}
    }
}
$entries=@($m.files)
if ($entries.Count -lt 2 -or $entries.Count -gt 200) {throw 'Invalid file count.'}
$seen=@{}
$total=0L
foreach ($e in $entries) {
    $rel=[string]$e.path
    # Fixed release tree; no rooted paths, dot segments, alternate data streams,
    # arbitrary extensions, or Windows device names.
    if ($rel -notmatch '^(?:OsamkaOS(?:Control)?\.exe|(?:CONTROL-SHA256|SHA256|SHA1|LICENSE)\.txt|README\.md|(?:Updates|USB|Optimization|Assets|Benchmarks)/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.(?:ps1|json|txt|cmd|jpg|md))$') {throw "Unexpected release path: $rel"}
    if ($rel -match '(?i)(^|/)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:[./]|$)' -or $seen.ContainsKey($rel)) {throw 'Reserved or duplicate release path.'}
    $seen[$rel]=$true
    if ($e.bytes -isnot [ValueType] -or $e.bytes -le 0 -or $e.bytes -gt 4MB -or $e.sha256 -notmatch '^[a-fA-F0-9]{64}$') {throw 'Invalid file metadata.'}
    $f=RegularFile (Join-Path $source ($rel.Replace('/','\')))
    if ($f.Length -ne $e.bytes -or (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash -ne $e.sha256) {throw "File integrity mismatch: $rel"}
    CheckPublisher $f.FullName
    $total+=$f.Length
}
if (-not $seen.ContainsKey('OsamkaOS.exe') -or -not $seen.ContainsKey('OsamkaOSControl.exe') -or -not $seen.ContainsKey('Optimization/Start-FirstLogon.ps1') -or $total -gt 20MB) {throw 'Incomplete or oversized release.'}
$dest=Join-Path $parent ('OsamkaOS-'+$m.version+'-'+[Guid]::NewGuid().ToString('N'))
[pscustomobject]@{version=$m.version;commit=$m.commit;fileCount=$entries.Count;bytes=$total;destination=$dest;publisherSignatureVerified=$verifyPublisher} | Format-List | Out-Host
if (-not $verifyPublisher) {Write-Warning 'Unsigned Alpha: SHA-256 verifies consistency, not publisher identity. Use an independently trusted manifest digest.'}
if (-not $Apply) {Write-Host 'Preview only. No files copied.';return}
if (-not $PSCmdlet.ShouldProcess($dest,'Stage new portable OsamkaOS release')) {return}
if ((Read-Host 'Type STAGE to copy verified release without launching it') -cne 'STAGE') {throw 'Cancelled.'}
$staging=$dest+'.partial'
New-Item -ItemType Directory -Path $staging | Out-Null
try {
    foreach ($e in $entries) {
        $rel=([string]$e.path).Replace('/','\')
        $target=Join-Path $staging $rel
        [IO.Directory]::CreateDirectory((Split-Path $target -Parent)) | Out-Null
        $f=RegularFile (Join-Path $source $rel)
        Copy-Item -LiteralPath $f.FullName -Destination $target
        if ((Get-Item -LiteralPath $target).Length -ne $e.bytes -or (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $e.sha256) {throw "Staged file mismatch: $rel"}
        CheckPublisher $target
    }
    Copy-Item -LiteralPath $manifest.FullName -Destination (Join-Path $staging 'RELEASE-MANIFEST.json')
    if ((Get-FileHash -LiteralPath (Join-Path $staging 'RELEASE-MANIFEST.json') -Algorithm SHA256).Hash -ne $ManifestSha256) {throw 'Staged manifest mismatch.'}
    [IO.Directory]::Move($staging,$dest)
    Write-Host "New portable version: $dest"
    Write-Host 'Open manually after reviewing provenance. Previous version and installed Windows payload remain unchanged.'
} catch {
    Write-Warning "Incomplete release retained at $staging. Do not run any file in it."
    throw
}
