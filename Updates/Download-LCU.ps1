#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Destination=(Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'OsamkaOS\Updates\19045.7943'),
    [switch]$LCUOnly
)
$ErrorActionPreference='Stop'
# Fixed Microsoft CDN URLs. SHA-1 in the filename is a transfer identifier, NOT publisher authentication.
$base='https://catalog.s.download.windowsupdate.com/c/msdownload/update/software/secu/2026/12/'
$packages=@(
    @{kb='KB5143583';name='windows10.0-kb5143583-x64';suffix='aa262933f1ea5287f2819bf875dfdf54c2647301';bytes=1033700528L;category='LCU'},
    @{kb='KB5137288';name='windows10.0-kb5137288-x64-ndp48';suffix='f5f423db3fcce3985ba509bb82f489bbfbcee03b';bytes=82544316L;category='NET48'},
    @{kb='KB5137285';name='windows10.0-kb5137285-x64-ndp481';suffix='ec424eeaad54167700c09cf52e3b9eda1311eb41';bytes=97766539L;category='NET481'}
)
if ($LCUOnly) {$packages=@($packages[0])}
$null=New-Item -ItemType Directory -Path $Destination -Force
$folder=Get-Item -LiteralPath $Destination
if ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Cache must be an ordinary directory.'}
function Check-Transfer([string]$Path,[hashtable]$Package) {
    $item=Get-Item -LiteralPath $Path
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -ne $Package.bytes) {throw 'Unexpected file size or type.'}
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA1).Hash -ne $Package.suffix) {throw 'Catalog transfer identifier mismatch.'}
}
$results=@()
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
foreach ($p in $packages) {
    $dir=Join-Path $folder.FullName $p.category
    $null=New-Item -ItemType Directory -Path $dir -Force
    if ((Get-Item -LiteralPath $dir).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Package directory must not be a reparse point.'}
    $file=Join-Path $dir ($p.name+'.msu')
    if (Test-Path -LiteralPath $file) {Check-Transfer $file $p}
    else {
        $temp=Join-Path $dir ([Guid]::NewGuid().ToString('N')+'.partial')
        try {
            Write-Host "Downloading Microsoft $($p.kb) x64..."
            Invoke-WebRequest -UseBasicParsing -Uri ($base+$p.name+'_'+$p.suffix+'.msu') -OutFile $temp -MaximumRedirection 0
            Check-Transfer $temp $p
            [IO.File]::Move($temp,$file)
        } finally {if (Test-Path -LiteralPath $temp) {Remove-Item -LiteralPath $temp -Force}}
    }
    $hash=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Host "$($p.kb) | $($p.bytes) bytes | SHA256: $hash"
    $results+= [pscustomobject]@{kb=$p.kb;category=$p.category;file=[IO.Path]::GetFileName($file);bytes=$p.bytes;sha256=$hash}
}
$report=[ordered]@{schema=1;targetBuild='19045.7943';state='Transfer checked only; not a trusted package plan or installation';packages=$results}
$report | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $folder.FullName 'DOWNLOAD-REPORT.json') -Encoding UTF8
Write-Host "Cache: $($folder.FullName)"
Write-Host 'Only downloads were performed. Publisher signature and applicability still need independent validation. Choose one .NET package and add any required prerequisites before servicing.'
