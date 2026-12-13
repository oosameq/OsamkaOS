#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Before,
    [Parameter(Mandatory=$true)][string]$After
)
$ErrorActionPreference='Stop'
# Compare user-exported Free Edition files. This is not an O&O launcher,
# configuration importer, or replacement for the vendor's restore functions.
function ReadProfile([string]$Path) {
    $file=Get-Item -LiteralPath $Path
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Extension -ne '.cfg' -or $file.Length -gt 2MB) {throw 'Expected regular exported O&O Free Edition CFG file.'}
    $map=@{}
    foreach ($line in (Get-Content -LiteralPath $file.FullName)) {
        if ([string]::IsNullOrWhiteSpace($line) -or $line.TrimStart().StartsWith('#')) {continue}
        if ($line -notmatch '^\s*([A-Za-z0-9_-]+)[\t;]([+-])(?:[\t;].*)?\s*$') {throw 'Unrecognized CFG entry; use the supported vendor export format.'}
        $id=$Matches[1];$state=$Matches[2]
        if ($map.ContainsKey($id)) {throw "Duplicate setting ID: $id"}
        $map[$id]=$state
    }
    if (-not $map.Count) {throw 'Empty configuration.'}
    [pscustomobject]@{map=$map;sha256=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash}
}
$a=ReadProfile $Before
$b=ReadProfile $After
$ids=@(@($a.map.Keys)+@($b.map.Keys) | Sort-Object -Unique)
$changes=@(foreach ($id in $ids) {
    $old=if ($a.map.ContainsKey($id)) {$a.map[$id]} else {$null}
    $new=if ($b.map.ContainsKey($id)) {$b.map[$id]} else {$null}
    if ($old -cne $new) {
        [pscustomobject]@{id=$id;before=$old;after=$new;status=if ($null -eq $old -or $null -eq $new) {'not-comparable'} else {'export-difference'}}
    }
})
$changes | Format-Table -AutoSize | Out-Host
[pscustomobject]@{schema=1;operation='oo-export-comparison';beforeSha256=$a.sha256;afterSha256=$b.sha256;changes=$changes;runtimeVerified=$false} | ConvertTo-Json -Depth 5
Write-Host 'Read-only export comparison. Differences do not prove effective Windows settings. Restore or import configurations manually in the official O&O application.'
