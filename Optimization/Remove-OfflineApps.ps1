#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory=$true)][string]$MountPath,
    [switch]$RemoveXboxApps,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
Import-Module Dism -ErrorAction Stop
$item=Get-Item -LiteralPath $MountPath
if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Expected regular offline mount directory.'}
$mount=$item.FullName.TrimEnd('\')
if ($mount -eq [IO.Path]::GetPathRoot($mount).TrimEnd('\') -or $mount -eq (Split-Path $env:SystemRoot -Parent).TrimEnd('\')) {throw 'Live Windows is not a valid target.'}
$matches=@(Get-WindowsImage -Mounted | Where-Object {$_.Path.TrimEnd('\') -eq $mount -and $_.MountStatus -eq 'Ok' -and $_.MountMode -eq 'ReadWrite'})
if ($matches.Count -ne 1) {throw 'Expected healthy writable DISM mount.'}
$allowed=@(
    'Microsoft.3DBuilder','Microsoft.Microsoft3DViewer','Microsoft.BingWeather','Microsoft.BingNews',
    'Microsoft.GetHelp','Microsoft.Getstarted','Microsoft.Messaging','Microsoft.MicrosoftOfficeHub',
    'Microsoft.MicrosoftSolitaireCollection','Microsoft.MixedReality.Portal','Microsoft.Office.OneNote',
    'Microsoft.OneConnect','Microsoft.People','Microsoft.Print3D','Microsoft.SkypeApp',
    'Microsoft.WindowsAlarms','Microsoft.WindowsFeedbackHub','Microsoft.WindowsMaps',
    'Microsoft.WindowsSoundRecorder','Microsoft.YourPhone','Microsoft.ZuneMusic','Microsoft.ZuneVideo',
    'MicrosoftTeams','Microsoft.549981C3F5F10','microsoft.windowscommunicationsapps'
)
# Xbox apps are optional: Game Pass and some games may rely on Xbox components.
# Preserve Gaming Services, XboxIdentityProvider, Store and dependency frameworks.
if ($RemoveXboxApps) {$allowed+=@('Microsoft.XboxApp','Microsoft.XboxGamingOverlay','Microsoft.XboxGameOverlay','Microsoft.XboxSpeechToTextOverlay','Microsoft.Xbox.TCUI')}
$inventory=@(Get-AppxProvisionedPackage -Path $mount)
$results=@()
foreach ($name in $allowed) {
    $packages=@($inventory | Where-Object DisplayName -eq $name)
    if (-not $packages.Count) {
        $results+=[pscustomobject]@{displayName=$name;packageName=$null;status='not-present'}
        continue
    }
    foreach ($package in $packages) {
        $status='planned'
        if ($Apply -and $PSCmdlet.ShouldProcess($package.PackageName,'Remove provisioned app from offline image')) {
            Remove-AppxProvisionedPackage -Path $mount -PackageName $package.PackageName -ErrorAction Stop | Out-Null
            $remaining=@(Get-AppxProvisionedPackage -Path $mount | Where-Object PackageName -eq $package.PackageName)
            if ($remaining.Count) {throw "Removal did not verify: $($package.PackageName)"}
            $status='removed'
        }
        $results+=[pscustomobject]@{displayName=$name;packageName=$package.PackageName;status=$status}
    }
}
# Caller owns WIM commit/discard; report records provisioned packages only.
[pscustomobject]@{
    schema=1
    operation='offline-appx'
    xboxAppsSelected=[bool]$RemoveXboxApps
    results=$results
}
