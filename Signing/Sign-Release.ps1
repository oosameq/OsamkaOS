#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory=$true)][string]$PackageDirectory,
    [Parameter(Mandatory=$true)][ValidatePattern('^[0-9A-Fa-f]{40}$')][string]$CertificateThumbprint,
    [Parameter(Mandatory=$true)][string]$SignTool,
    [Parameter(Mandatory=$true)][ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$ManifestSha256,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
# Run on a trusted signing workstation, not an arbitrary CI runner.
# The SHA-1 thumbprint selects the certificate; signatures use SHA-256.
$root=Get-Item -LiteralPath $PackageDirectory
if (-not $root.PSIsContainer -or $root.PSProvider.Name -ne 'FileSystem') {throw 'Expected extracted Alpha package.'}
for ($p=$root;$null -ne $p;$p=$p.Parent) {if ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Reparse paths not accepted.'}}
$tool=Get-Item -LiteralPath $SignTool
$toolSig=Get-AuthenticodeSignature -LiteralPath $tool.FullName
if ($tool.Name -ne 'signtool.exe' -or $toolSig.Status -ne 'Valid' -or $toolSig.SignerCertificate.Subject -notmatch '(^|,\s*)O=Microsoft Corporation(,|$)') {throw 'Use the trusted Microsoft Windows SDK SignTool.'}
$cert=Get-Item -LiteralPath ("Cert:\CurrentUser\My\"+$CertificateThumbprint)
if (-not $cert.HasPrivateKey -or $cert.NotBefore -gt (Get-Date) -or $cert.NotAfter -lt (Get-Date) -or -not ($cert.EnhancedKeyUsageList.ObjectId -contains '1.3.6.1.5.5.7.3.3')) {throw 'A valid code-signing certificate with accessible private key is required.'}
$manifest=Join-Path $root.FullName 'RELEASE-MANIFEST.json'
$raw=[IO.File]::ReadAllBytes($manifest)
$sha=[Security.Cryptography.SHA256]::Create()
try {$digest=[BitConverter]::ToString($sha.ComputeHash($raw)).Replace('-','')} finally {$sha.Dispose()}
if ($digest -ne $ManifestSha256) {throw 'Untrusted source manifest.'}
$m=[Text.Encoding]::UTF8.GetString($raw).TrimStart([char]0xFEFF) | ConvertFrom-Json
if ($m.schema -ne 1 -or $m.product -ne 'OsamkaOS' -or $m.architecture -ne 'x64' -or $m.version -notmatch '^\d+\.\d+\.\d+-alpha\.\d+$' -or $m.commit -notmatch '^[a-f0-9]{40}$') {throw 'Unexpected manifest.'}
$seen=@{}
foreach ($e in @($m.files)) {
    $rel=[string]$e.path
    if ($rel -notmatch '^(?:OsamkaOS(?:Control)?\.exe|(?:CONTROL-SHA256|SHA256|SHA1|LICENSE)\.txt|README\.md|(?:Updates|USB|Optimization|Assets|Benchmarks)/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.(?:ps1|json|txt|cmd|jpg|md))$' -or $seen.ContainsKey($rel)) {throw 'Unexpected or duplicate path.'}
    if ($rel -match '(?i)(^|/)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:[./]|$)') {throw 'Reserved path.'}
    $seen[$rel]=$true
    $f=Get-Item -LiteralPath (Join-Path $root.FullName ($rel.Replace('/','\')))
    if ($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Unexpected file type.'}
    for ($p=$f.Directory;$null -ne $p;$p=$p.Parent) {if ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Reparse path.'}}
    if ($f.Length -ne $e.bytes -or (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash -ne $e.sha256) {throw "Source file mismatch: $rel"}
}
if (-not $seen.ContainsKey('OsamkaOS.exe') -or -not $seen.ContainsKey('OsamkaOSControl.exe')) {throw 'Incomplete build.'}
$dest=Join-Path $root.Parent.FullName ('OsamkaOS-signed-'+[Guid]::NewGuid().ToString('N'))
Write-Host "Publisher: $($cert.Subject); source: $($m.commit); output: $dest"
if (-not $Apply) {Write-Host 'Preview only.';return}
if (-not $PSCmdlet.ShouldProcess($dest,'Sign a new copy of the trusted release')) {return}
if ((Read-Host 'Type SIGN RELEASE') -cne 'SIGN RELEASE') {throw 'Cancelled.'}
$stage=$dest+'.partial'
New-Item -ItemType Directory -Path $stage | Out-Null
foreach ($e in @($m.files)) {
    $rel=([string]$e.path).Replace('/','\')
    $target=Join-Path $stage $rel
    [IO.Directory]::CreateDirectory((Split-Path $target -Parent)) | Out-Null
    Copy-Item -LiteralPath (Join-Path $root.FullName $rel) -Destination $target
    if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $e.sha256) {throw 'Staged copy mismatch.'}
    if ([IO.Path]::GetExtension($target) -in @('.exe','.ps1')) {
        & $tool.FullName sign /sha1 $CertificateThumbprint /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 $target | Out-Host
        if ($LASTEXITCODE -ne 0) {throw "Signing failed: $rel"}
        & $tool.FullName verify /pa /v $target | Out-Host
        if ($LASTEXITCODE -ne 0) {throw "Signature verification failed: $rel"}
        $sig=Get-AuthenticodeSignature -LiteralPath $target
        if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Thumbprint -ne $CertificateThumbprint -or -not $sig.TimeStamperCertificate) {throw "Unexpected publisher or missing timestamp: $rel"}
    }
}
(Get-FileHash -LiteralPath (Join-Path $stage 'OsamkaOS.exe') -Algorithm SHA256).Hash | Set-Content -LiteralPath (Join-Path $stage 'SHA256.txt')
(Get-FileHash -LiteralPath (Join-Path $stage 'OsamkaOS.exe') -Algorithm SHA1).Hash | Set-Content -LiteralPath (Join-Path $stage 'SHA1.txt')
(Get-FileHash -LiteralPath (Join-Path $stage 'OsamkaOSControl.exe') -Algorithm SHA256).Hash | Set-Content -LiteralPath (Join-Path $stage 'CONTROL-SHA256.txt')
$m.files=@(Get-ChildItem -LiteralPath $stage -File -Recurse | Sort-Object FullName | ForEach-Object {
    [ordered]@{path=$_.FullName.Substring($stage.Length+1).Replace('\','/');bytes=$_.Length;sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()}
})
$m | Add-Member -NotePropertyName publisherThumbprint -NotePropertyValue $CertificateThumbprint.ToUpperInvariant() -Force
$m | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $stage 'RELEASE-MANIFEST.json') -Encoding UTF8
$digest=(Get-FileHash -LiteralPath (Join-Path $stage 'RELEASE-MANIFEST.json') -Algorithm SHA256).Hash
$digest | Set-Content -LiteralPath (Join-Path $stage 'RELEASE-MANIFEST-SHA256.txt')
[IO.Directory]::Move($stage,$dest)
Write-Host "Signed release: $dest"
Write-Host "Publish manifest SHA-256 separately through a trusted channel: $digest"
