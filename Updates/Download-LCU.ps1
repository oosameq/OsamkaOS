#Requires -Version 5.1
[CmdletBinding()]
param([string]$Destination=(Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'OsamkaOS\Updates\19045.7943'))
$ErrorActionPreference='Stop'
# Fixed Microsoft CDN URL for the catalog x64 LCU. SHA-1 in the filename
# is a legacy transfer identifier, NOT publisher authentication.
$url='https://catalog.s.download.windowsupdate.com/c/msdownload/update/software/secu/2026/12/windows10.0-kb5143583-x64_aa262933f1ea5287f2819bf875dfdf54c2647301.msu'
$expectedBytes=1033700528L
$expectedSha1='aa262933f1ea5287f2819bf875dfdf54c2647301'
$null=New-Item -ItemType Directory -Path $Destination -Force
$folder=Get-Item -LiteralPath $Destination
if ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Cache must be an ordinary directory.'}
$file=Join-Path $folder.FullName 'windows10.0-kb5143583-x64.msu'
function Check-Transfer([string]$Path) {
    $item=Get-Item -LiteralPath $Path
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -ne $expectedBytes) {throw 'Unexpected file size or type.'}
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA1).Hash -ne $expectedSha1) {throw 'Catalog transfer identifier mismatch.'}
}
if (Test-Path -LiteralPath $file) {Check-Transfer $file}
else {
    $temp=Join-Path $folder.FullName ([Guid]::NewGuid().ToString('N')+'.partial')
    try {
        Write-Host 'Downloading Microsoft KB5143583 x64 (approximately 986 MiB)...'
        [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $temp -MaximumRedirection 0
        Check-Transfer $temp
        [IO.File]::Move($temp,$file)
    } finally {if (Test-Path -LiteralPath $temp) {Remove-Item -LiteralPath $temp -Force}}
}
$hash=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "Downloaded: $file"
Write-Host "SHA256: $hash"
Write-Host 'Transfer checked. Publisher signature and applicability still need independent validation before servicing. Not installed.'
