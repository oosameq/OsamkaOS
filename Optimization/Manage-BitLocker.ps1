#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [ValidatePattern('^[A-Za-z]:$')][string]$MountPoint,
    [switch]$Apply,
    [switch]$PauseAfterInventory
)
$ErrorActionPreference='Stop'
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2') {throw 'Expected Windows 10 22H2.'}
if (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT') {throw 'Not supported in WinPE.'}
Import-Module BitLocker -ErrorAction Stop
# Never print KeyProtector objects: they can contain recovery secrets.
function Status([string]$Letter) {
    $b=Get-BitLockerVolume -MountPoint $Letter -ErrorAction Stop
    [pscustomobject]@{mountPoint=$b.MountPoint;volumeType=[string]$b.VolumeType;status=[string]$b.VolumeStatus;protection=[string]$b.ProtectionStatus;encryptedPercent=$b.EncryptionPercentage;lockStatus=[string]$b.LockStatus}
}
if (-not $MountPoint) {
    Get-BitLockerVolume | Select-Object MountPoint,VolumeType,VolumeStatus,ProtectionStatus,EncryptionPercentage,LockStatus | Format-Table -AutoSize
    if ($Apply) {throw 'Specify exactly one mount point to request decryption.'}
    if ($PauseAfterInventory) {Read-Host 'Press Enter to return to the configurator' | Out-Null}
    return
}
$before=Status $MountPoint
$before | Format-List | Out-Host
if (-not $Apply) {Write-Host 'Read-only inventory. No encryption changes.';return}
if ($before.status -eq 'FullyDecrypted') {Write-Host 'Already fully decrypted. No changes.';return}
if ($before.status -ne 'FullyEncrypted' -or $before.lockStatus -ne 'Unlocked' -or $before.volumeType -notin @('OperatingSystem','FixedData')) {throw 'Only fully encrypted, unlocked OS or fixed-data volumes are accepted. Use Windows BitLocker settings for other states.'}
$vol=Get-Volume -DriveLetter $MountPoint.Substring(0,1)
if (-not $vol.UniqueId -or $vol.DriveType -ne 'Fixed') {throw 'Expected identifiable fixed volume.'}
Write-Warning 'Decryption removes protection at rest and may take a long time. Back up files and recovery keys separately. Do not remove BitLocker system components.'
if (-not $PSCmdlet.ShouldProcess($MountPoint,'Start BitLocker decryption of this volume only')) {return}
if ((Read-Host 'Type BACKUP to confirm files and recovery keys are backed up') -cne 'BACKUP') {throw 'Cancelled.'}
if ((Read-Host "Type DECRYPT $MountPoint on $env:COMPUTERNAME") -cne "DECRYPT $MountPoint") {throw 'Cancelled.'}
$check=Get-Volume -DriveLetter $MountPoint.Substring(0,1)
if ($check.UniqueId -ne $vol.UniqueId -or (Status $MountPoint).status -ne 'FullyEncrypted') {throw 'Volume identity or state changed.'}
Disable-BitLocker -MountPoint $MountPoint -ErrorAction Stop | Out-Null
$after=Status $MountPoint
$after | Format-List | Out-Host
Write-Host 'Decryption requested. Do not treat protection as removed until the volume is FullyDecrypted with 0 percent encrypted.'
$report=[pscustomobject]@{schema=1;operation='bitlocker-decryption';createdUtc=[DateTime]::UtcNow.ToString('o');before=$before;after=$after;fullyDecrypted=($after.status -eq 'FullyDecrypted' -and $after.encryptedPercent -eq 0)}
$dir=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) ('OsamkaOS-bitlocker-'+[Guid]::NewGuid().ToString('N'))
$acl=New-Object System.Security.AccessControl.DirectorySecurity
$acl.SetAccessRuleProtection($true,$false)
foreach ($sid in @('S-1-5-18','S-1-5-32-544')) {
    $identity=[System.Security.Principal.SecurityIdentifier]::new($sid)
    $rule=[System.Security.AccessControl.FileSystemAccessRule]::new($identity,[System.Security.AccessControl.FileSystemRights]::FullControl,([System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit),[System.Security.AccessControl.PropagationFlags]::None,[System.Security.AccessControl.AccessControlType]::Allow)
    $acl.AddAccessRule($rule)
}
[IO.Directory]::CreateDirectory($dir,$acl) | Out-Null
$report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $dir 'BITLOCKER-REPORT.json') -Encoding UTF8
Write-Host 'Rerun without Apply to check progress. Re-encryption requires separate explicit configuration and recovery key backup.'
