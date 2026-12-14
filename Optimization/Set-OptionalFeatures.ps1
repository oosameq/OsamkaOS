#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([switch]$Apply)
$ErrorActionPreference='Stop'
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2' -or (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT')) {throw 'Expected installed Windows 10 22H2.'}
Import-Module Dism -ErrorAction Stop
# Explicitly limited to legacy/optional clients; no .NET, DirectPlay, virtualization, security or servicing changes.
$allowed=@('TelnetClient','TFTP','Printing-XPSServices-Features','WorkFolders-Client','MicrosoftWindowsPowerShellV2Root')
$available=@(Get-WindowsOptionalFeature -Online -ErrorAction Stop)
$results=@(foreach($name in $allowed) {
    $feature=@($available | Where-Object FeatureName -eq $name)
    [pscustomobject]@{name=$name;before=if($feature.Count -eq 1){[string]$feature[0].State}else{'not-present'};after=$null;status='not-selected';restartNeeded=$false;error=$null}
})
$results | Format-Table name,before | Out-Host
if (-not $Apply) {return}
Write-Host 'Choose only components that you do not use. XPS printing, Work Folders and legacy clients may be needed by some users.'
$selected=@(foreach($r in $results) {
    if($r.before -eq 'Enabled' -and (Read-Host "Disable $($r.name)? Type YES") -ceq 'YES') {$r}
})
if(-not $selected.Count){Write-Host 'Nothing selected.';return}
if((Read-Host 'Type DISABLE FEATURES to apply selected changes') -cne 'DISABLE FEATURES'){return}
$root=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) ('OsamkaOS-features-'+[Guid]::NewGuid().ToString('N'))
$acl=New-Object System.Security.AccessControl.DirectorySecurity
$acl.SetAccessRuleProtection($true,$false)
$acl.SetOwner([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
foreach($id in @('S-1-5-18','S-1-5-32-544')){
    $rule=[Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($id),[Security.AccessControl.FileSystemRights]::FullControl,([Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit),[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow)
    $acl.AddAccessRule($rule)
}
[IO.Directory]::CreateDirectory($root,$acl) | Out-Null
$path=Join-Path $root 'FEATURES-REPORT.json'
$report=[pscustomobject]@{schema=1;operation='optional-features';createdUtc=[DateTime]::UtcNow.ToString('o');changes=$results;restoreNote='Use Windows Optional Features to re-enable individually. No feature payload removal.'}
function SaveReport {
    $tmp=$path+'.tmp'
    $report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $tmp -Encoding UTF8
    if(Test-Path -LiteralPath $path){[IO.File]::Replace($tmp,$path,$null)}else{[IO.File]::Move($tmp,$path)}
}
SaveReport
foreach($r in $selected){
    if(-not $PSCmdlet.ShouldProcess($r.name,'Disable optional Windows feature')){continue}
    $r.status='started';SaveReport
    try {
        $out=Disable-WindowsOptionalFeature -Online -FeatureName $r.name -NoRestart -ErrorAction Stop
        $r.restartNeeded=[bool]$out.RestartNeeded
        $r.after=[string](Get-WindowsOptionalFeature -Online -FeatureName $r.name -ErrorAction Stop).State
        $r.status=if($r.after -eq 'Disabled'){'verified'}elseif($r.after -eq 'DisablePending'){'restart-required'}else{'not-verified'}
        if($r.status -eq 'not-verified'){throw 'Unexpected feature state.'}
    } catch {$r.status='failed';$r.error=$_.Exception.Message;SaveReport;throw}
    SaveReport
}
$results | Format-Table name,before,after,status | Out-Host
Write-Host "Report: $path"
Write-Host 'Restart if required and verify. Re-enable a feature through OptionalFeatures.exe if needed.'
