#Requires -Version 5.1
#Requires -RunAsAdministrator
param([Parameter(Mandatory=$true)][ValidateSet('Install','Disable','Enable','Uninstall','ScanNow')][string]$Action)
$ErrorActionPreference='Stop'
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2' -or (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT')) {throw 'Expected installed Windows 10 22H2.'}
$root=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'OsamkaOS Health'
$worker=Join-Path $root 'Health-Worker.ps1'
$ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$names=@('OsamkaOS Health Monitor','OsamkaOS Health Repair')
function TaskArgs([string]$Mode) {'-NoLogo -NoProfile -NonInteractive -File "'+$worker+'" -Mode '+$Mode}
function OwnedTask([string]$Name) {
    $task=Get-ScheduledTask -TaskPath '\' -TaskName $Name -ErrorAction SilentlyContinue
    if(-not $task){return}
    $mode=if($Name -eq $names[0]){'Monitor'}else{'Repair'}
    if(@($task.Actions).Count -ne 1 -or $task.Actions[0].Execute -ine $ps -or $task.Actions[0].Arguments -cne (TaskArgs $mode)){throw "Task name collision: $Name"}
    $task
}
if($Action -eq 'Install'){
    if(Test-Path -LiteralPath $root){throw 'Installed directory already exists. Review existing installation first.'}
    foreach($n in $names){if(Get-ScheduledTask -TaskPath '\' -TaskName $n -ErrorAction SilentlyContinue){throw "Existing task: $n"}}
    if((Read-Host 'Install trusted OsamkaOS Health files and enable SYSTEM scheduled diagnosis and repair? Type INSTALL HEALTH') -cne 'INSTALL HEALTH'){return}
    $acl=New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true,$false)
    $acl.SetOwner([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
    foreach($id in @('S-1-5-18','S-1-5-32-544','S-1-5-32-545')){
        $rights=if($id -eq 'S-1-5-32-545'){[Security.AccessControl.FileSystemRights]::ReadAndExecute}else{[Security.AccessControl.FileSystemRights]::FullControl}
        $rule=[Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($id),$rights,([Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit),[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow)
        $acl.AddAccessRule($rule)
    }
    [IO.Directory]::CreateDirectory($root,$acl) | Out-Null
    $created=@()
    try {
        foreach($file in @('OsamkaOSHealth.exe','Health-GUI.ps1','Health-Worker.ps1','Health-Manage.ps1')){
            $src=Get-Item -LiteralPath (Join-Path $PSScriptRoot $file)
            if($src.PSIsContainer -or ($src.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Invalid source: $file"}
            $hash=(Get-FileHash -LiteralPath $src.FullName -Algorithm SHA256).Hash
            $dest=Join-Path $root $file
            [IO.File]::Copy($src.FullName,$dest,$false)
            if((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -cne $hash){throw "Copy mismatch: $file"}
        }
        $principal=New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $quick=New-ScheduledTaskTrigger -Daily -At '00:00'
        $repeat=New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 1)
        $quick.Repetition=$repeat.Repetition
        $qs=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -Priority 7 -ExecutionTimeLimit (New-TimeSpan -Minutes 5) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        $repair=New-ScheduledTaskTrigger -Daily -At '00:02'
        $repair.Repetition=$repeat.Repetition
        $rs=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -RunOnlyIfIdle -IdleDuration (New-TimeSpan -Minutes 15) -IdleWaitTimeout (New-TimeSpan -Hours 12) -DontStopOnIdleEnd -DontStopIfGoingOnBatteries -Priority 8 -ExecutionTimeLimit ([TimeSpan]::Zero)
        Register-ScheduledTask -TaskPath '\' -TaskName $names[0] -Action (New-ScheduledTaskAction -Execute $ps -Argument (TaskArgs 'Monitor')) -Trigger $quick -Settings $qs -Principal $principal -Description 'Lightweight OsamkaOS health inventory every 5 minutes.' | Out-Null
        $created+=$names[0]
        Register-ScheduledTask -TaskPath '\' -TaskName $names[1] -Action (New-ScheduledTaskAction -Execute $ps -Argument (TaskArgs 'Repair')) -Trigger $repair -Settings $rs -Principal $principal -Description 'Idle repair queue checked every 5 minutes; targeted SFC on changes, weekly full maintenance.' | Out-Null
        $created+=$names[1]
        Start-ScheduledTask -TaskPath '\' -TaskName $names[0]
        Write-Host "Installed: $root"
    }catch{
        foreach($n in $created){Unregister-ScheduledTask -TaskPath '\' -TaskName $n -Confirm:$false -ErrorAction SilentlyContinue}
        throw "Installation incomplete; inspect protected directory and task status. $($_.Exception.Message)"
    }
}else{
    $owned=@(foreach($n in $names){OwnedTask $n})
    if(-not $owned.Count){throw 'No matching installed tasks.'}
    if($Action -eq 'ScanNow'){
        if(-not (OwnedTask $names[0])){throw 'Monitor task missing.'}
        Start-ScheduledTask -TaskPath '\' -TaskName $names[0];return
    }
    if((Read-Host "Type $Action to confirm (running repairs will not be stopped)") -cne $Action){return}
    foreach($task in $owned){
        switch($Action){
            'Disable' {Disable-ScheduledTask -InputObject $task | Out-Null}
            'Enable' {Enable-ScheduledTask -InputObject $task | Out-Null}
            'Uninstall' {if($task.State -eq 'Running'){throw 'A task is running. Disable future runs, then uninstall after it finishes.'}}
        }
    }
    if($Action -eq 'Uninstall'){
        foreach($task in $owned){Unregister-ScheduledTask -TaskPath '\' -TaskName $task.TaskName -Confirm:$false}
        Write-Host 'Tasks removed. Protected application and last reports retained for manual administrator removal.'
    }
}
