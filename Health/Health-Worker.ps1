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
    if($Mode -eq 'Repair'){
        $pending=(Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
        if($pending -or $v.FreeSpace -lt 15GB){
            $r.status='deferred';$r.checks+= [ordered]@{name='repair-gate';status='deferred';result="Pending reboot: $pending; free bytes: $($v.FreeSpace)"}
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
    if($r.status -eq 'running'){$r.status=if(@($r.checks | Where-Object status -eq 'error').Count){'attention-required'}else{'completed'}}
}catch{
    $r.status='error';$r.checks+= [ordered]@{name='worker';status='error';result=$_.Exception.Message}
}finally{$r.endUtc=[DateTime]::UtcNow.ToString('o');Save}
if($r.status -eq 'error'){exit 1}
