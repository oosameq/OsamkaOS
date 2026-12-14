#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([switch]$Apply)
$ErrorActionPreference='Stop'
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2' -or (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT')) {throw 'Expected installed Windows 10 22H2.'}
# Limited optional services: no networking, update, defender, audio, input, printing, gaming or driver services.
$allowed=@('Fax','MapsBroker','RetailDemo','WMPNetworkSvc')
$services=@(Get-CimInstance Win32_Service | Where-Object Name -in $allowed)
$services | Select-Object Name,StartMode,State | Format-Table | Out-Host
if(-not $Apply){return}
$restore=(Read-Host 'Create a Windows restore point first? Type YES') -ceq 'YES'
$selected=@(foreach($s in $services){
    if($s.StartMode -eq 'Auto' -and (Read-Host "Set $($s.Name) to Manual? Type YES") -ceq 'YES'){$s}
})
if(-not $restore -and -not $selected.Count){return}
if((Read-Host 'Type MAINTENANCE to continue') -cne 'MAINTENANCE'){return}
$root=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) ('OsamkaOS-maintenance-'+[Guid]::NewGuid().ToString('N'))
$acl=New-Object System.Security.AccessControl.DirectorySecurity
$acl.SetAccessRuleProtection($true,$false)
$acl.SetOwner([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
foreach($id in @('S-1-5-18','S-1-5-32-544')){
    $rule=[Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($id),[Security.AccessControl.FileSystemRights]::FullControl,([Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit),[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow)
    $acl.AddAccessRule($rule)
}
[IO.Directory]::CreateDirectory($root,$acl) | Out-Null
$path=Join-Path $root 'MAINTENANCE-REPORT.json'
$report=[pscustomobject]@{schema=1;operation='maintenance';createdUtc=[DateTime]::UtcNow.ToString('o');restorePoint='not-selected';changes=@();restoreNote='Use services.msc to restore recorded startup mode. No service is stopped.'}
function SaveReport {
    $tmp=$path+'.tmp'
    $report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $tmp -Encoding UTF8
    if(Test-Path -LiteralPath $path){[IO.File]::Replace($tmp,$path,$null)}else{[IO.File]::Move($tmp,$path)}
}
SaveReport
if($restore -and $PSCmdlet.ShouldProcess('System Restore','Create restore point')){
    try{
        $points=@(Get-ComputerRestorePoint -ErrorAction Stop)
        $description='OsamkaOS '+[Guid]::NewGuid().ToString('N')
        Checkpoint-Computer -Description $description -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        $new=@(Get-ComputerRestorePoint -ErrorAction Stop | Where-Object Description -eq $description)
        if($new.Count -ne 1 -or $new[0].SequenceNumber -in @($points.SequenceNumber)){throw 'New restore point was not observed. System Protection or daily limit may prevent creation.'}
        $report.restorePoint='verified'
    }catch{$report.restorePoint='not-verified: '+$_.Exception.Message;SaveReport;throw}
    SaveReport
}
foreach($s in $selected){
    if(-not $PSCmdlet.ShouldProcess($s.Name,'Set service startup type to Manual')){continue}
    $r=[pscustomobject]@{name=$s.Name;before=$s.StartMode;after=$null;status='started';error=$null}
    $report.changes+= $r;SaveReport
    try{
        $current=Get-CimInstance Win32_Service -Filter ("Name='"+$s.Name+"'") -ErrorAction Stop
        if($current.StartMode -ne $s.StartMode){throw 'Service configuration changed since preview.'}
        Set-Service -Name $s.Name -StartupType Manual -ErrorAction Stop
        $r.after=(Get-CimInstance Win32_Service -Filter ("Name='"+$s.Name+"'") -ErrorAction Stop).StartMode
        if($r.after -ne 'Manual'){throw 'Service readback mismatch.'}
        $r.status='verified'
    }catch{$r.status='failed';$r.error=$_.Exception.Message;SaveReport;throw}
    SaveReport
}
Write-Host "Maintenance report: $path"
