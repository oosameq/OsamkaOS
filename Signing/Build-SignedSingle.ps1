#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory=$true)][string]$SignedPackageDirectory,
    [Parameter(Mandatory=$true)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ManifestSha256,
    [Parameter(Mandatory=$true)][ValidatePattern('^[0-9a-fA-F]{40}$')][string]$CertificateThumbprint,
    [Parameter(Mandatory=$true)][string]$SignTool,
    [Parameter(Mandatory=$true)][string]$OutputDirectory,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
# Use only on the trusted signing workstation, after Sign-Release.ps1.
$src=(Get-Item -LiteralPath $SignedPackageDirectory).FullName
$manifest=Join-Path $src 'RELEASE-MANIFEST.json'
if ((Get-FileHash -LiteralPath $manifest -Algorithm SHA256).Hash -ne $ManifestSha256) {throw 'Signed package manifest mismatch.'}
$m=Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
if ($m.publisherThumbprint -ne $CertificateThumbprint) {throw 'Publisher pin mismatch.'}
$tool=Get-Item -LiteralPath $SignTool
$sig=Get-AuthenticodeSignature -LiteralPath $tool.FullName
if ($tool.Name -ne 'signtool.exe' -or $sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch '(^|,\s*)O=Microsoft Corporation(,|$)') {throw 'Use Microsoft SDK SignTool.'}
$cert=Get-Item -LiteralPath ("Cert:\CurrentUser\My\"+$CertificateThumbprint)
if (-not $cert.HasPrivateKey) {throw 'Publisher signing key unavailable.'}
$seen=@{}
foreach ($entry in @($m.files)) {
    $rel=[string]$entry.path
    if ($rel -notmatch '^(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.(?:exe|ps1|json|txt|cmd|jpg|md)$' -or $seen.ContainsKey($rel)) {throw 'Invalid entry.'}
    $seen[$rel]=$true
    $file=Get-Item -LiteralPath (Join-Path $src ($rel.Replace('/','\')))
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -ne $entry.bytes -or (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne $entry.sha256) {throw "Mismatch: $rel"}
    if ($file.Extension -in @('.exe','.ps1')) {
        $signature=Get-AuthenticodeSignature -LiteralPath $file.FullName
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Thumbprint -ne $CertificateThumbprint -or -not $signature.TimeStamperCertificate) {throw "Unsigned or untrusted inner file: $rel"}
    }
}
foreach ($f in Get-ChildItem -LiteralPath $src -Recurse -File) {
    $rel=$f.FullName.Substring($src.Length+1).Replace('\','/')
    if (-not $seen.ContainsKey($rel) -and $rel -notin @('RELEASE-MANIFEST.json','RELEASE-MANIFEST-SHA256.txt')) {throw "Unexpected file: $rel"}
}
$parent=Get-Item -LiteralPath $OutputDirectory
if (-not $parent.PSIsContainer) {throw 'Expected existing output directory.'}
$work=Join-Path $parent.FullName ('OsamkaOS-single-'+[Guid]::NewGuid().ToString('N'))
if (-not $Apply) {Write-Host "Preview: signed single EXE will be built in $work";return}
if (-not $PSCmdlet.ShouldProcess($work,'Build and sign standalone OsamkaOS executable')) {return}
if ((Read-Host 'Type SIGN SINGLE') -cne 'SIGN SINGLE') {throw 'Cancelled.'}
New-Item -ItemType Directory -Path $work | Out-Null
$bundle=Join-Path (Split-Path $PSScriptRoot -Parent) 'Bundle'
$gen=Join-Path $work 'generated'
$build=Join-Path $work 'build'
& (Join-Path $bundle 'Pack.ps1') -PackageDirectory $src -GeneratedDirectory $gen
& cmake -S $bundle -B $build -A x64 "-DGENERATED_DIR=$gen"
if ($LASTEXITCODE -ne 0) {throw 'CMake configuration failed.'}
& cmake --build $build --config Release
if ($LASTEXITCODE -ne 0) {throw 'Compilation failed.'}
$file=Join-Path $build 'Release\OsamkaOS.exe'
& $tool.FullName sign /sha1 $CertificateThumbprint /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 $file
if ($LASTEXITCODE -ne 0) {throw 'Signing failed.'}
& $tool.FullName verify /pa /v $file
if ($LASTEXITCODE -ne 0) {throw 'Signature verification failed.'}
$signature=Get-AuthenticodeSignature -LiteralPath $file
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Thumbprint -ne $CertificateThumbprint -or -not $signature.TimeStamperCertificate) {throw 'Final signature invalid.'}
$final=Join-Path $work 'OsamkaOS.exe'
Move-Item -LiteralPath $file -Destination $final
Write-Host "Signed single EXE: $final"
Write-Host "SHA-256: $((Get-FileHash -LiteralPath $final -Algorithm SHA256).Hash)"
