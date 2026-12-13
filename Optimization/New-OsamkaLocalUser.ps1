#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory=$true,ParameterSetName='Name')][string]$Name,
    [Parameter(Mandatory=$true,ParameterSetName='Hex')][ValidatePattern('^(?:[0-9A-Fa-f]{4}){1,20}$')][string]$NameHex,
    [switch]$Administrator,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
if ($NameHex) {
    $bytes=[byte[]]@(for ($i=0;$i -lt $NameHex.Length;$i+=2) {[Convert]::ToByte($NameHex.Substring($i,2),16)})
    $Name=[Text.Encoding]::Unicode.GetString($bytes)
}
if (-not [Environment]::Is64BitProcess) {throw 'Use x64 Windows PowerShell.'}
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2') {throw 'Expected installed Windows 10 22H2.'}
if ($Name.Length -lt 1 -or $Name.Length -gt 20 -or $Name -ne $Name.Trim() -or $Name -match '["/\\\[\]:;|=,+*?<>@\x00-\x1f]' -or $Name -match '^[. ]+$' -or $Name.EndsWith('.')) {throw 'Invalid local account name.'}
Import-Module Microsoft.PowerShell.LocalAccounts -ErrorAction Stop
if (@(Get-LocalUser | Where-Object Name -eq $Name).Count) {throw 'Account already exists. Existing accounts are not modified.'}
$groupSid=if ($Administrator) {'S-1-5-32-544'} else {'S-1-5-32-545'}
$group=Get-LocalGroup -SID $groupSid
Write-Host "Target: LIVE installed computer $env:COMPUTERNAME | Account: $Name | Group: $($group.Name)"
if (-not $Apply) {Write-Host 'Preview only. No account created.';return}
if (-not $PSCmdlet.ShouldProcess("$env:COMPUTERNAME\$Name",'Create local account')) {return}
if ((Read-Host "Type CREATE $env:COMPUTERNAME to confirm this computer") -cne "CREATE $env:COMPUTERNAME") {throw 'Cancelled.'}
$password=Read-Host 'Enter a new nonempty account password (not saved to logs)' -AsSecureString
if ($password.Length -eq 0) {$password.Dispose();throw 'Empty passwords are not accepted.'}
try {
    $user=New-LocalUser -Name $Name -Password $password -Disabled -Description 'Local account created with OsamkaOS' -ErrorAction Stop
    try {
        $users=Get-LocalGroup -SID 'S-1-5-32-545'
        if (-not (@(Get-LocalGroupMember -Group $users | Where-Object {$_.SID -eq $user.SID}).Count)) {Add-LocalGroupMember -Group $users -Member $user -ErrorAction Stop}
        if ($Administrator) {Add-LocalGroupMember -Group $group -Member $user -ErrorAction Stop}
        if (-not (@(Get-LocalGroupMember -Group $group | Where-Object {$_.SID -eq $user.SID}).Count)) {throw 'Group membership not verified.'}
        Enable-LocalUser -SID $user.SID
        $verified=Get-LocalUser -SID $user.SID
        if (-not $verified.Enabled) {throw 'Account was not enabled.'}
        [pscustomobject]@{operation='create-local-user';name=$verified.Name;sid=$verified.SID.Value;administrator=[bool]$Administrator;enabled=$verified.Enabled}
    } catch {
        Disable-LocalUser -SID $user.SID -ErrorAction SilentlyContinue
        throw "Account configuration failed. Newly created account may remain disabled; existing users unchanged. $($_.Exception.Message)"
    }
} finally {$password.Dispose()}
