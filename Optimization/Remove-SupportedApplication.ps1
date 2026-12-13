#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory=$true)][ValidateSet('OneDrive','Edge')][string]$Application,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2') {throw 'Expected Windows 10 22H2.'}
$display=if ($Application -eq 'Edge') {'Microsoft Edge'} else {'Microsoft OneDrive'}
function Inventory {
    $paths=@(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    @(Get-ItemProperty -Path $paths -ErrorAction SilentlyContinue | Where-Object DisplayName -eq $display | Select-Object DisplayName,DisplayVersion,Publisher,NoRemove,SystemComponent)
}
$before=@(Inventory)
$before | Format-Table -AutoSize | Out-Host
if ($Application -eq 'OneDrive') {
    Write-Warning 'Finish synchronization, confirm local/offline copies of needed files and back up data before unlinking or uninstalling OneDrive. Do not delete the synced folder.'
} else {
    Write-Warning 'Install an alternative browser first, export needed browser data, and uninstall only if Windows offers the supported option. WebView2 Runtime is not a removal target.'
}
if (-not $Apply) {Write-Host 'Preview only. No uninstall attempted.';return}
if (-not $PSCmdlet.ShouldProcess($display,'Open supported Windows uninstall settings')) {return}
if ((Read-Host "Type REMOVE $Application to open Apps and Features") -cne "REMOVE $Application") {throw 'Cancelled.'}
Start-Process 'ms-settings:appsfeatures'
Write-Host "In Apps and Features, choose $display and Uninstall if available. If Windows does not permit removal, leave it installed."
Write-Host 'No forced uninstall, registry tampering or folder deletion will be attempted.'
Read-Host 'After closing the uninstall dialog, press Enter to inspect registration again' | Out-Null
$after=@(Inventory)
$status=if ($after.Count) {'registered-or-removal-unavailable'} elseif ($before.Count) {'registration-no-longer-detected'} else {'registration-not-detected'}
$report=[pscustomobject]@{
    schema=1
    operation='supported-app-removal'
    application=$display
    createdUtc=[DateTime]::UtcNow.ToString('o')
    status=$status
    before=$before
    after=$after
    fullRemovalVerified=$false
}
$dir=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('OsamkaOS-app-'+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
$path=Join-Path $dir 'APP-REMOVAL-REPORT.json'
$report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $path -Encoding UTF8
$report | Format-List | Out-Host
Write-Host "Report: $path. Registry inventory does not prove complete removal. Other user profiles are not inspected."
