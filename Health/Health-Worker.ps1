#Requires -Version 5.1
#Requires -RunAsAdministrator
param([Parameter(Mandatory=$true)][ValidateSet('Monitor','Repair')][string]$Mode)
$ErrorActionPreference='Stop'
$root=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'OsamkaOS Health'
if ($PSScriptRoot -ine $root -or ((Get-Item -LiteralPath $root).Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Use protected installed copy.'}
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2' -or (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT')) {throw 'Expected installed Windows 10 22H2.'}
$r=[ordered]@{schema=1;mode=$Mode;startUtc=[DateTime]::UtcNow.ToString('o');endUtc=$null;status='running';checks=@()}
$p=Join-Path $root ("Last-$Mode.json")
function ReadPrevious([string]$Path) {
    if(-not (Test-Path -LiteralPath $Path -PathType Leaf)){return $null}
    $f=Get-Item -LiteralPath $Path
    if($f.Length -gt 256KB -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Invalid prior report.'}
    Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
}
$previous=ReadPrevious $p
$r.changeToken=$null
$r.attemptedToken=$null
$r.lastAttemptUtc=$null
$r.lastFullAttemptUtc=$null
$requested=$false
$fullDue=$false
$changed=@()
if($Mode -eq 'Monitor'){
    # Fixed protected-system file list only. A changed hash is a trigger, not proof of corruption.
    $files=@('ntoskrnl.exe','kernel32.dll','kernelbase.dll','ntdll.dll','user32.dll','advapi32.dll','winload.efi','services.exe')
    $snapshot=@(foreach($name in $files){
        $file=Join-Path ([Environment]::SystemDirectory) $name
        try{
            $item=Get-Item -LiteralPath $file -ErrorAction Stop
            if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Unexpected reparse point.'}
            [pscustomobject]@{name=$name;hash=(Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction Stop).Hash;state='read'}
        }catch{
            [pscustomobject]@{name=$name;hash=$null;state='unavailable'}
        }
    })
    $r.snapshot=$snapshot
    $r.changeToken=$previous.changeToken
    foreach($item in $snapshot){
        $old=@($previous.snapshot | Where-Object name -eq $item.name)
        if(($old.Count -eq 1 -and ($old[0].hash -ne $item.hash -or $old[0].state -ne $item.state)) -or ($old.Count -eq 0 -and $item.state -ne 'read')){$changed+=$item.name}
    }
    if($changed.Count){$r.changeToken=[Guid]::NewGuid().ToString('N')}
    $r.changedFiles=$changed
    # Retain only unconsumed requests, without forgetting changes detected during a repair.
    $lastRepair=ReadPrevious (Join-Path $root 'Last-Repair.json')
    $priorPending=if($previous.changeToken -and $previous.changeToken -ne $lastRepair.attemptedToken){@($previous.pendingFiles)}else{@()}
    $r.pendingFiles=@(@($priorPending)+@($changed) | Where-Object {$_ -in $files} | Sort-Object -Unique)
}else{
    $monitor=ReadPrevious (Join-Path $root 'Last-Monitor.json')
    $r.attemptedToken=$previous.attemptedToken
    $r.lastAttemptUtc=$previous.lastAttemptUtc
    $r.lastFullAttemptUtc=$previous.lastFullAttemptUtc
    $now=[DateTimeOffset]::UtcNow
    $requested=[bool]$monitor.changeToken -and $monitor.changeToken -ne $previous.attemptedToken
    $fullDue=-not $previous.lastFullAttemptUtc -or ($now-[DateTimeOffset]::Parse($previous.lastFullAttemptUtc)).TotalDays -ge 7
    $cooldown= $previous.lastAttemptUtc -and ($now-[DateTimeOffset]::Parse($previous.lastAttemptUtc)).TotalMinutes -lt 60
    if(((-not $requested) -and (-not $fullDue)) -or $cooldown){return}
    $changed=@($monitor.pendingFiles | Where-Object {$_ -in @('ntoskrnl.exe','kernel32.dll','kernelbase.dll','ntdll.dll','user32.dll','advapi32.dll','winload.efi','services.exe')})
}

function Save {
    $tmp=$p+'.tmp'
    $r | ConvertTo-Json -Depth 7 | Set-Content -LiteralPath $tmp -Encoding UTF8
    if(Test-Path -LiteralPath $p){[IO.File]::Replace($tmp,$p,$null)}else{[IO.File]::Move($tmp,$p)}
}
function Record([string]$Name,[scriptblock]$Action) {
    try {$r.checks+= [ordered]@{name=$Name;status='observed';result=(& $Action)}}
    catch {$r.checks+= [ordered]@{name=$Name;status='error';result=$_.Exception.Message}}
    Save
}
Save
try {
    $drive=[IO.Path]::GetPathRoot([Environment]::SystemDirectory).TrimEnd('\')
    $v=Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='"+$drive+"'")
    Record 'system-drive' {[ordered]@{freeGiB=[math]::Round($v.FreeSpace/1GB,2);lowSpace=($v.FreeSpace -lt 10GB)}}
    Record 'memory' {
        $m=Get-CimInstance Win32_OperatingSystem
        [ordered]@{freeMiB=[math]::Round($m.FreePhysicalMemory/1024);totalMiB=[math]::Round($m.TotalVisibleMemorySize/1024)}
    }
    Record 'recent-system-errors' {
        $events=@(Get-WinEvent -FilterHashtable @{LogName='System';Level=1,2;StartTime=(Get-Date).AddHours(-24)} -MaxEvents 200 -ErrorAction SilentlyContinue)
        [ordered]@{sampleCount=$events.Count;maxSample=200;sources=@($events | Group-Object ProviderName | Sort-Object Count -Descending | Select-Object -First 10 Name,Count)}
    }
    Record 'update-services' {Get-Service wuauserv,BITS,CryptSvc | Select-Object Name,Status,StartType}
    if($Mode -eq 'Monitor'){
        $r.checks+= [ordered]@{name='watched-system-files';status=if($changed.Count){'change-detected'}else{'no-new-change'};result=@($changed)}
        Save
    }
    if($Mode -eq 'Repair'){
        $pending=(Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
        if($pending -or $v.FreeSpace -lt 15GB){
            $r.status='deferred';$r.checks+= [ordered]@{name='repair-gate';status='deferred';result="Pending reboot: $pending; free bytes: $($v.FreeSpace)"}
        }else{
            $r.lastAttemptUtc=[DateTimeOffset]::UtcNow.ToString('o')
            if($requested){$r.attemptedToken=$monitor.changeToken}
            if($fullDue){$r.lastFullAttemptUtc=$r.lastAttemptUtc}
            Save
            if($requested -and -not $fullDue -and $changed.Count){
                # Official targeted SFC: Windows decides whether a protected file requires repair.
                foreach($name in $changed){
                    $target=Join-Path ([Environment]::SystemDirectory) $name
                    $sfc=Join-Path ([Environment]::SystemDirectory) 'sfc.exe'
                    $output=@(& $sfc "/scanfile=$target" 2>&1 | ForEach-Object {([string]$_).Replace([string][char]0,'')})
                    $code=$LASTEXITCODE
                    $r.checks+= [ordered]@{name="SFC targeted: $name";status='completed-review-CBS-log';result=[ordered]@{exitCode=$code;output=@($output | Select-Object -Last 12)}}
                    Save
                    if($code -ne 0){$r.status='attention-required'}
                }
            }else{
            Import-Module Dism -ErrorAction Stop
            $scan=Repair-WindowsImage -Online -ScanHealth -ErrorAction Stop
            $state=[string]$scan.ImageHealthState
            $r.checks+= [ordered]@{name='DISM scan';status='observed';result=$state};Save
            if($state -eq 'Repairable'){
                $fix=Repair-WindowsImage -Online -RestoreHealth -NoRestart -ErrorAction Stop
                $after=Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop
                $r.checks+= [ordered]@{name='DISM restore';status=if([string]$after.ImageHealthState -eq 'Healthy'){'verified'}else{'not-verified'};result=[ordered]@{imageHealth=[string]$after.ImageHealthState;restartNeeded=$fix.RestartNeeded}};Save
                if([string]$after.ImageHealthState -ne 'Healthy' -or $fix.RestartNeeded){$r.status='attention-required'}
            }elseif($state -ne 'Healthy'){$r.status='attention-required'}
            if($r.status -eq 'running'){
                $sfc=Join-Path ([Environment]::SystemDirectory) 'sfc.exe'
                $output=@(& $sfc /scannow 2>&1 | ForEach-Object {([string]$_).Replace([string][char]0,'')})
                $code=$LASTEXITCODE
                $r.checks+= [ordered]@{name='SFC scan and repair';status='completed-review-CBS-log';result=[ordered]@{exitCode=$code;output=@($output | Select-Object -Last 25);log='Windows\Logs\CBS\CBS.log'}};Save
                if($code -ne 0){$r.status='attention-required'}
            }
            }
        }
    }
    if($r.status -eq 'running'){$r.status=if(@($r.checks | Where-Object status -eq 'error').Count){'attention-required'}else{'completed'}}
}catch{
    $r.status='error';$r.checks+= [ordered]@{name='worker';status='error';result=$_.Exception.Message}
}finally{$r.endUtc=[DateTime]::UtcNow.ToString('o');Save}
if($r.status -eq 'error'){exit 1}
