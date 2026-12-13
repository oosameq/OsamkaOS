#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [switch]$SystemManagedPagefile,
    [switch]$MemoryCompression,
    [switch]$ProgramsScheduling,
    [switch]$UltimatePerformance,
    [string]$Restore,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
if (-not [Environment]::Is64BitProcess) {throw 'Use x64 Windows PowerShell.'}
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2') {throw 'Expected installed Windows 10 22H2.'}
if (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT') {throw 'Not supported in WinPE.'}
$machine=[string](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Cryptography').MachineGuid
if (-not $machine) {throw 'Machine identifier unavailable.'}
$priorityPath='SYSTEM\CurrentControlSet\Control\PriorityControl'
$memoryPath='SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
$powerExe=Join-Path $env:SystemRoot 'System32\powercfg.exe'
$guidPattern='(?i)[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}'
function Power([string[]]$Arguments) {
    $out=& $powerExe @Arguments
    if ($LASTEXITCODE -ne 0) {throw "powercfg failed ($LASTEXITCODE): $($Arguments[0])"}
    $out
}
function ActiveScheme {
    $match=[regex]::Match(((Power @('/getactivescheme')) -join ' '),$guidPattern)
    if (-not $match.Success) {throw 'Cannot determine active power plan.'}
    $match.Value.ToLowerInvariant()
}
function ReadPriority {
    $k=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($priorityPath)
    if (-not $k) {throw 'PriorityControl key not found.'}
    try {
        $exists=$k.GetValueNames() -contains 'Win32PrioritySeparation'
        if ($exists -and $k.GetValueKind('Win32PrioritySeparation') -ne [Microsoft.Win32.RegistryValueKind]::DWord) {throw 'Unexpected priority registry type.'}
        [pscustomobject]@{exists=$exists;value=if ($exists) {[int]$k.GetValue('Win32PrioritySeparation')} else {0}}
    } finally {$k.Dispose()}
}
function WritePriority($Value) {
    $k=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($priorityPath,$true)
    if (-not $k) {throw 'Cannot open PriorityControl for writing.'}
    try {
        if ($Value.exists) {$k.SetValue('Win32PrioritySeparation',[int]$Value.value,[Microsoft.Win32.RegistryValueKind]::DWord)}
        else {$k.DeleteValue('Win32PrioritySeparation',$false)}
    } finally {$k.Dispose()}
}
function ReadPagefile {
    $cs=Get-CimInstance -ClassName Win32_ComputerSystem
    $k=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($memoryPath)
    if (-not $k) {throw 'Memory Management key not found.'}
    try {
        $exists=$k.GetValueNames() -contains 'PagingFiles'
        if ($exists -and $k.GetValueKind('PagingFiles') -ne [Microsoft.Win32.RegistryValueKind]::MultiString) {throw 'Unexpected PagingFiles registry type.'}
        [pscustomobject]@{automatic=[bool]$cs.AutomaticManagedPagefile;exists=$exists;values=@(if ($exists) {$k.GetValue('PagingFiles')})}
    } finally {$k.Dispose()}
}
function SetAutomaticPagefile([bool]$Value) {
    Get-CimInstance -ClassName Win32_ComputerSystem | Set-CimInstance -Property @{AutomaticManagedPagefile=$Value} | Out-Null
    if ((ReadPagefile).automatic -ne $Value) {throw 'Automatic pagefile setting did not verify.'}
}
function RestorePagefile($Value) {
    SetAutomaticPagefile ([bool]$Value.automatic)
    if (-not $Value.automatic) {
        $k=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($memoryPath,$true)
        if (-not $k) {throw 'Cannot open Memory Management for restore.'}
        try {
            if ($Value.exists) {$k.SetValue('PagingFiles',[string[]]@($Value.values),[Microsoft.Win32.RegistryValueKind]::MultiString)}
            else {$k.DeleteValue('PagingFiles',$false)}
        } finally {$k.Dispose()}
    }
}
function ReadCompression {[bool](Get-MMAgent -ErrorAction Stop).MemoryCompression}
function SetCompression([bool]$Value) {
    if ($Value) {Enable-MMAgent -MemoryCompression -ErrorAction Stop}
    else {Disable-MMAgent -MemoryCompression -ErrorAction Stop}
    if ((ReadCompression) -ne $Value) {throw 'Memory compression setting did not verify.'}
}
function EqualState($A,$B) {
    (ConvertTo-Json -InputObject $A -Depth 6 -Compress) -ceq (ConvertTo-Json -InputObject $B -Depth 6 -Compress)
}
function Snapshot([string]$Name) {
    switch ($Name) {
        'pagefile' {ReadPagefile}
        'compression' {ReadCompression}
        'scheduling' {ReadPriority}
        'power' {ActiveScheme}
        default {throw 'Unexpected operation.'}
    }
}
function SaveJournal {
    $temp=$journalPath+'.tmp'
    $journal | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temp -Encoding UTF8
    if (Test-Path -LiteralPath $journalPath) {[IO.File]::Replace($temp,$journalPath,$null)}
    else {[IO.File]::Move($temp,$journalPath)}
}
if ($Restore) {
    if ($SystemManagedPagefile -or $MemoryCompression -or $ProgramsScheduling -or $UltimatePerformance) {throw 'Do not combine restore and optimization selections.'}
    $file=Get-Item -LiteralPath $Restore
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -gt 1MB -or $file.Name -ne 'PERFORMANCE-REPORT.json') {throw 'Expected local performance report.'}
    $journal=Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
    if ($journal.schema -ne 1 -or $journal.machine -ne $machine -or $journal.operation -ne 'performance') {throw 'Report belongs to another machine or schema.'}
    $seen=@{}
    foreach ($entry in @($journal.changes)) {
        if ($entry.name -notin @('pagefile','compression','scheduling','power') -or $seen.ContainsKey([string]$entry.name)) {throw 'Invalid or duplicate operation.'}
        $seen[[string]$entry.name]=$true
        if ($entry.status -ne 'verified') {continue}
        switch ($entry.name) {
            'pagefile' {
                if ($entry.before.automatic -isnot [bool] -or $entry.before.exists -isnot [bool] -or $entry.after.automatic -isnot [bool] -or -not $entry.after.automatic) {throw 'Invalid pagefile report.'}
                if (-not $entry.before.automatic) {
                    foreach ($v in @($entry.before.values)) {
                        if ($v -isnot [string] -or $v -notmatch '^[A-Za-z]:\\pagefile\.sys\s+\d+\s+\d+$') {throw 'Unsupported custom pagefile entry; restore manually.'}
                    }
                }
            }
            'compression' {if ($entry.before -isnot [bool] -or $entry.after -ne $true) {throw 'Invalid compression report.'}}
            'scheduling' {if ($entry.before.exists -isnot [bool] -or $entry.before.value -isnot [int] -or $entry.after.value -ne 38 -or -not $entry.after.exists) {throw 'Invalid scheduling report.'}}
            'power' {if ($entry.before -notmatch "^$guidPattern$" -or $entry.after -notmatch "^$guidPattern$" -or $entry.after -ne $journal.createdPlan) {throw 'Invalid power scheme report.'}}
        }
    }
    $journal.changes | Select-Object name,status,before,after | Format-Table -AutoSize | Out-Host
    if (-not $Apply) {Write-Host 'Restore preview only.';return}
    if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME,'Restore verified performance settings from local report')) {return}
    if ((Read-Host "Type RESTORE $env:COMPUTERNAME") -cne "RESTORE $env:COMPUTERNAME") {throw 'Cancelled.'}
    $results=@()
    foreach ($entry in @($journal.changes)) {
        $status='skipped-unverified'
        $errorText=$null
        if ($entry.status -eq 'verified') {
            try {
                $current=Snapshot $entry.name
                if (EqualState $current $entry.before) {$status='already-restored'}
                elseif (-not (EqualState $current $entry.after)) {$status='conflict-not-changed'}
                else {
                    switch ($entry.name) {
                        'pagefile' {RestorePagefile $entry.before}
                        'compression' {SetCompression $entry.before}
                        'scheduling' {WritePriority $entry.before}
                        'power' {Power @('/setactive',[string]$entry.before) | Out-Null}
                    }
                    if (-not (EqualState (Snapshot $entry.name) $entry.before)) {throw 'Restored state did not verify.'}
                    $status='restored'
                }
            } catch {$status='failed';$errorText=$_.Exception.Message}
        }
        $results+=[pscustomobject]@{name=$entry.name;status=$status;error=$errorText}
    }
    $results | Format-Table -AutoSize | Out-Host
    Write-Host 'The duplicated power plan is retained; no existing plan is deleted. Restart before checking runtime effects.'
    if (@($results | Where-Object status -in @('failed','conflict-not-changed','skipped-unverified')).Count) {throw 'Restore incomplete; review statuses and original report.'}
    return
}
$names=@()
if ($SystemManagedPagefile) {$names+='pagefile'}
if ($MemoryCompression) {$names+='compression'}
if ($ProgramsScheduling) {$names+='scheduling'}
if ($UltimatePerformance) {$names+='power'}
if (-not $names.Count) {throw 'Select at least one performance option.'}
$changes=@(foreach ($name in $names) {
    $before=Snapshot $name
    if ($name -eq 'pagefile' -and -not $before.automatic) {
        foreach ($v in @($before.values)) {
            if ($v -isnot [string] -or $v -notmatch '^[A-Za-z]:\\pagefile\.sys\s+\d+\s+\d+$') {throw 'Unsupported custom pagefile layout; no settings changed.'}
        }
    }
    [pscustomobject]@{name=$name;before=$before;after=$null;status='planned';error=$null}
})
$changes | Select-Object name,before | Format-Table -AutoSize | Out-Host
if ($UltimatePerformance) {Write-Warning 'Ultimate Performance may increase heat and power consumption; no FPS gain is guaranteed.'}
if (-not $Apply) {Write-Host 'Preview only. No settings changed.';return}
if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME,'Apply selected performance settings to live Windows')) {return}
if ((Read-Host "Type OPTIMIZE $env:COMPUTERNAME") -cne "OPTIMIZE $env:COMPUTERNAME") {throw 'Cancelled.'}
# A fresh administrator/SYSTEM-only journal directory, created before changes.
$root=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) ('OsamkaOS-performance-'+[Guid]::NewGuid().ToString('N'))
$acl=New-Object System.Security.AccessControl.DirectorySecurity
$acl.SetAccessRuleProtection($true,$false)
foreach ($sid in @('S-1-5-18','S-1-5-32-544')) {
    $identity=[System.Security.Principal.SecurityIdentifier]::new($sid)
    $rule=[System.Security.AccessControl.FileSystemAccessRule]::new($identity,[System.Security.AccessControl.FileSystemRights]::FullControl,([System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit),[System.Security.AccessControl.PropagationFlags]::None,[System.Security.AccessControl.AccessControlType]::Allow)
    $acl.AddAccessRule($rule)
}
[IO.Directory]::CreateDirectory($root,$acl) | Out-Null
$journalPath=Join-Path $root 'PERFORMANCE-REPORT.json'
$journal=[pscustomobject]@{schema=1;operation='performance';machine=$machine;createdUtc=[DateTime]::UtcNow.ToString('o');createdPlan=if ($UltimatePerformance) {[Guid]::NewGuid().ToString()} else {$null};changes=$changes;restartRecommended=$true}
SaveJournal
Write-Host "Recovery journal: $journalPath"
foreach ($entry in $changes) {
    $entry.status='started'
    SaveJournal
    try {
        if (-not (EqualState (Snapshot $entry.name) $entry.before)) {throw 'Setting changed since snapshot.'}
        switch ($entry.name) {
            'pagefile' {if (-not $entry.before.automatic) {SetAutomaticPagefile $true}}
            'compression' {if (-not $entry.before) {SetCompression $true}}
            'scheduling' {WritePriority ([pscustomobject]@{exists=$true;value=38})}
            'power' {
                Power @('/duplicatescheme','e9a42b02-d5df-448d-aa00-03f14749eb61',$journal.createdPlan) | Out-Null
                Power @('/changename',$journal.createdPlan,'OsamkaOS Ultimate Performance') | Out-Null
                Power @('/setactive',$journal.createdPlan) | Out-Null
            }
        }
        $entry.after=Snapshot $entry.name
        $ok=switch ($entry.name) {
            'pagefile' {$entry.after.automatic}
            'compression' {$entry.after -eq $true}
            'scheduling' {$entry.after.exists -and $entry.after.value -eq 38}
            'power' {$entry.after -eq $journal.createdPlan}
        }
        if (-not $ok) {throw 'Requested setting did not verify.'}
        $entry.status='verified'
    } catch {
        $entry.status='failed'
        $entry.error=$_.Exception.Message
        SaveJournal
        throw "Optimization stopped. Review recovery journal $journalPath. A failed operation may have partially changed settings. $($entry.error)"
    }
    SaveJournal
}
$changes | Select-Object name,status,before,after | Format-Table -AutoSize | Out-Host
Write-Host 'Selected configuration verified. Restart before checking actual memory, scheduling or gaming performance.'
) {throw 'Unsupported custom pagefile entry; restore manually.'}}}
            }
            'compression' {if ($entry.before -isnot [bool] -or $entry.after -ne $true) {throw 'Invalid compression report.'}}
            'scheduling' {if ($entry.before.exists -isnot [bool] -or $entry.before.value -isnot [int] -or $entry.after.value -ne 38 -or -not $entry.after.exists) {throw 'Invalid scheduling report.'}}
            'power' {if ($entry.before -notmatch "^$guidPattern$" -or $entry.after -notmatch "^$guidPattern$" -or $entry.after -ne $journal.createdPlan) {throw 'Invalid power scheme report.'}}
        }
    }
    $journal.changes | Select-Object name,status,before,after | Format-Table -AutoSize | Out-Host
    if (-not $Apply) {Write-Host 'Restore preview only.';return}
    if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME,'Restore verified performance settings from local report')) {return}
    if ((Read-Host "Type RESTORE $env:COMPUTERNAME") -cne "RESTORE $env:COMPUTERNAME") {throw 'Cancelled.'}
    $results=@()
    foreach ($entry in @($journal.changes)) {
        $status='skipped-unverified'
        $errorText=$null
        if ($entry.status -eq 'verified') {
            try {
                $current=Snapshot $entry.name
                if (EqualState $current $entry.before) {$status='already-restored'}
                elseif (-not (EqualState $current $entry.after)) {$status='conflict-not-changed'}
                else {
                    switch ($entry.name) {
                        'pagefile' {RestorePagefile $entry.before}
                        'compression' {SetCompression $entry.before}
                        'scheduling' {WritePriority $entry.before}
                        'power' {Power @('/setactive',[string]$entry.before) | Out-Null}
                    }
                    if (-not (EqualState (Snapshot $entry.name) $entry.before)) {throw 'Restored state did not verify.'}
                    $status='restored'
                }
            } catch {$status='failed';$errorText=$_.Exception.Message}
        }
        $results+=[pscustomobject]@{name=$entry.name;status=$status;error=$errorText}
    }
    $results | Format-Table -AutoSize | Out-Host
    Write-Host 'The duplicated power plan is retained; no existing plan is deleted. Restart before checking runtime effects.'
    if (@($results | Where-Object status -in @('failed','conflict-not-changed','skipped-unverified')).Count) {throw 'Restore incomplete; review statuses and original report.'}
    return
}
$names=@()
if ($SystemManagedPagefile) {$names+='pagefile'}
if ($MemoryCompression) {$names+='compression'}
if ($ProgramsScheduling) {$names+='scheduling'}
if ($UltimatePerformance) {$names+='power'}
if (-not $names.Count) {throw 'Select at least one performance option.'}
$changes=@(foreach ($name in $names) {
    $before=Snapshot $name
    [pscustomobject]@{name=$name;before=$before;after=$null;status='planned';error=$null}
})
$changes | Select-Object name,before | Format-Table -AutoSize | Out-Host
if ($UltimatePerformance) {Write-Warning 'Ultimate Performance may increase heat and power consumption; no FPS gain is guaranteed.'}
if (-not $Apply) {Write-Host 'Preview only. No settings changed.';return}
if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME,'Apply selected performance settings to live Windows')) {return}
if ((Read-Host "Type OPTIMIZE $env:COMPUTERNAME") -cne "OPTIMIZE $env:COMPUTERNAME") {throw 'Cancelled.'}
# A fresh administrator/SYSTEM-only journal directory, created before changes.
$root=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) ('OsamkaOS-performance-'+[Guid]::NewGuid().ToString('N'))
$acl=New-Object System.Security.AccessControl.DirectorySecurity
$acl.SetAccessRuleProtection($true,$false)
foreach ($sid in @('S-1-5-18','S-1-5-32-544')) {
    $identity=New-Object System.Security.Principal.SecurityIdentifier($sid)
    $rule=New-Object System.Security.AccessControl.FileSystemAccessRule($identity,'FullControl','ContainerInherit,ObjectInherit','None','Allow')
    $acl.AddAccessRule($rule)
}
[IO.Directory]::CreateDirectory($root,$acl) | Out-Null
$journalPath=Join-Path $root 'PERFORMANCE-REPORT.json'
$journal=[pscustomobject]@{schema=1;operation='performance';machine=$machine;createdUtc=[DateTime]::UtcNow.ToString('o');createdPlan=if ($UltimatePerformance) {[Guid]::NewGuid().ToString()} else {$null};changes=$changes;restartRecommended=$true}
SaveJournal
Write-Host "Recovery journal: $journalPath"
foreach ($entry in $changes) {
    $entry.status='started'
    SaveJournal
    try {
        if (-not (EqualState (Snapshot $entry.name) $entry.before)) {throw 'Setting changed since snapshot.'}
        switch ($entry.name) {
            'pagefile' {if (-not $entry.before.automatic) {SetAutomaticPagefile $true}}
            'compression' {if (-not $entry.before) {SetCompression $true}}
            'scheduling' {WritePriority ([pscustomobject]@{exists=$true;value=38})}
            'power' {
                Power @('/duplicatescheme','e9a42b02-d5df-448d-aa00-03f14749eb61',$journal.createdPlan) | Out-Null
                Power @('/changename',$journal.createdPlan,'OsamkaOS Ultimate Performance') | Out-Null
                Power @('/setactive',$journal.createdPlan) | Out-Null
            }
        }
        $entry.after=Snapshot $entry.name
        $ok=switch ($entry.name) {
            'pagefile' {$entry.after.automatic}
            'compression' {$entry.after -eq $true}
            'scheduling' {$entry.after.exists -and $entry.after.value -eq 38}
            'power' {$entry.after -eq $journal.createdPlan}
        }
        if (-not $ok) {throw 'Requested setting did not verify.'}
        $entry.status='verified'
    } catch {
        $entry.status='failed'
        $entry.error=$_.Exception.Message
        SaveJournal
        throw "Optimization stopped. Review recovery journal $journalPath. A failed operation may have partially changed settings. $($entry.error)"
    }
    SaveJournal
}
$changes | Select-Object name,status,before,after | Format-Table -AutoSize | Out-Host
Write-Host 'Selected configuration verified. Restart before checking actual memory, scheduling or gaming performance.'
) {throw 'Unsupported custom pagefile layout; no settings changed.'}}
    }
    [pscustomobject]@{name=$name;before=$before;after=$null;status='planned';error=$null}
})
$changes | Select-Object name,before | Format-Table -AutoSize | Out-Host
if ($UltimatePerformance) {Write-Warning 'Ultimate Performance may increase heat and power consumption; no FPS gain is guaranteed.'}
if (-not $Apply) {Write-Host 'Preview only. No settings changed.';return}
if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME,'Apply selected performance settings to live Windows')) {return}
if ((Read-Host "Type OPTIMIZE $env:COMPUTERNAME") -cne "OPTIMIZE $env:COMPUTERNAME") {throw 'Cancelled.'}
# A fresh administrator/SYSTEM-only journal directory, created before changes.
$root=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) ('OsamkaOS-performance-'+[Guid]::NewGuid().ToString('N'))
$acl=New-Object System.Security.AccessControl.DirectorySecurity
$acl.SetAccessRuleProtection($true,$false)
foreach ($sid in @('S-1-5-18','S-1-5-32-544')) {
    $identity=New-Object System.Security.Principal.SecurityIdentifier($sid)
    $rule=New-Object System.Security.AccessControl.FileSystemAccessRule($identity,'FullControl','ContainerInherit,ObjectInherit','None','Allow')
    $acl.AddAccessRule($rule)
}
[IO.Directory]::CreateDirectory($root,$acl) | Out-Null
$journalPath=Join-Path $root 'PERFORMANCE-REPORT.json'
$journal=[pscustomobject]@{schema=1;operation='performance';machine=$machine;createdUtc=[DateTime]::UtcNow.ToString('o');createdPlan=if ($UltimatePerformance) {[Guid]::NewGuid().ToString()} else {$null};changes=$changes;restartRecommended=$true}
SaveJournal
Write-Host "Recovery journal: $journalPath"
foreach ($entry in $changes) {
    $entry.status='started'
    SaveJournal
    try {
        if (-not (EqualState (Snapshot $entry.name) $entry.before)) {throw 'Setting changed since snapshot.'}
        switch ($entry.name) {
            'pagefile' {if (-not $entry.before.automatic) {SetAutomaticPagefile $true}}
            'compression' {if (-not $entry.before) {SetCompression $true}}
            'scheduling' {WritePriority ([pscustomobject]@{exists=$true;value=38})}
            'power' {
                Power @('/duplicatescheme','e9a42b02-d5df-448d-aa00-03f14749eb61',$journal.createdPlan) | Out-Null
                Power @('/changename',$journal.createdPlan,'OsamkaOS Ultimate Performance') | Out-Null
                Power @('/setactive',$journal.createdPlan) | Out-Null
            }
        }
        $entry.after=Snapshot $entry.name
        $ok=switch ($entry.name) {
            'pagefile' {$entry.after.automatic}
            'compression' {$entry.after -eq $true}
            'scheduling' {$entry.after.exists -and $entry.after.value -eq 38}
            'power' {$entry.after -eq $journal.createdPlan}
        }
        if (-not $ok) {throw 'Requested setting did not verify.'}
        $entry.status='verified'
    } catch {
        $entry.status='failed'
        $entry.error=$_.Exception.Message
        SaveJournal
        throw "Optimization stopped. Review recovery journal $journalPath. A failed operation may have partially changed settings. $($entry.error)"
    }
    SaveJournal
}
$changes | Select-Object name,status,before,after | Format-Table -AutoSize | Out-Host
Write-Host 'Selected configuration verified. Restart before checking actual memory, scheduling or gaming performance.'
) {throw 'Unsupported custom pagefile entry; restore manually.'}}}
            }
            'compression' {if ($entry.before -isnot [bool] -or $entry.after -ne $true) {throw 'Invalid compression report.'}}
            'scheduling' {if ($entry.before.exists -isnot [bool] -or $entry.before.value -isnot [int] -or $entry.after.value -ne 38 -or -not $entry.after.exists) {throw 'Invalid scheduling report.'}}
            'power' {if ($entry.before -notmatch "^$guidPattern$" -or $entry.after -notmatch "^$guidPattern$" -or $entry.after -ne $journal.createdPlan) {throw 'Invalid power scheme report.'}}
        }
    }
    $journal.changes | Select-Object name,status,before,after | Format-Table -AutoSize | Out-Host
    if (-not $Apply) {Write-Host 'Restore preview only.';return}
    if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME,'Restore verified performance settings from local report')) {return}
    if ((Read-Host "Type RESTORE $env:COMPUTERNAME") -cne "RESTORE $env:COMPUTERNAME") {throw 'Cancelled.'}
    $results=@()
    foreach ($entry in @($journal.changes)) {
        $status='skipped-unverified'
        $errorText=$null
        if ($entry.status -eq 'verified') {
            try {
                $current=Snapshot $entry.name
                if (EqualState $current $entry.before) {$status='already-restored'}
                elseif (-not (EqualState $current $entry.after)) {$status='conflict-not-changed'}
                else {
                    switch ($entry.name) {
                        'pagefile' {RestorePagefile $entry.before}
                        'compression' {SetCompression $entry.before}
                        'scheduling' {WritePriority $entry.before}
                        'power' {Power @('/setactive',[string]$entry.before) | Out-Null}
                    }
                    if (-not (EqualState (Snapshot $entry.name) $entry.before)) {throw 'Restored state did not verify.'}
                    $status='restored'
                }
            } catch {$status='failed';$errorText=$_.Exception.Message}
        }
        $results+=[pscustomobject]@{name=$entry.name;status=$status;error=$errorText}
    }
    $results | Format-Table -AutoSize | Out-Host
    Write-Host 'The duplicated power plan is retained; no existing plan is deleted. Restart before checking runtime effects.'
    if (@($results | Where-Object status -in @('failed','conflict-not-changed','skipped-unverified')).Count) {throw 'Restore incomplete; review statuses and original report.'}
    return
}
$names=@()
if ($SystemManagedPagefile) {$names+='pagefile'}
if ($MemoryCompression) {$names+='compression'}
if ($ProgramsScheduling) {$names+='scheduling'}
if ($UltimatePerformance) {$names+='power'}
if (-not $names.Count) {throw 'Select at least one performance option.'}
$changes=@(foreach ($name in $names) {
    $before=Snapshot $name
    [pscustomobject]@{name=$name;before=$before;after=$null;status='planned';error=$null}
})
$changes | Select-Object name,before | Format-Table -AutoSize | Out-Host
if ($UltimatePerformance) {Write-Warning 'Ultimate Performance may increase heat and power consumption; no FPS gain is guaranteed.'}
if (-not $Apply) {Write-Host 'Preview only. No settings changed.';return}
if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME,'Apply selected performance settings to live Windows')) {return}
if ((Read-Host "Type OPTIMIZE $env:COMPUTERNAME") -cne "OPTIMIZE $env:COMPUTERNAME") {throw 'Cancelled.'}
# A fresh administrator/SYSTEM-only journal directory, created before changes.
$root=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) ('OsamkaOS-performance-'+[Guid]::NewGuid().ToString('N'))
$acl=New-Object System.Security.AccessControl.DirectorySecurity
$acl.SetAccessRuleProtection($true,$false)
foreach ($sid in @('S-1-5-18','S-1-5-32-544')) {
    $identity=New-Object System.Security.Principal.SecurityIdentifier($sid)
    $rule=New-Object System.Security.AccessControl.FileSystemAccessRule($identity,'FullControl','ContainerInherit,ObjectInherit','None','Allow')
    $acl.AddAccessRule($rule)
}
[IO.Directory]::CreateDirectory($root,$acl) | Out-Null
$journalPath=Join-Path $root 'PERFORMANCE-REPORT.json'
$journal=[pscustomobject]@{schema=1;operation='performance';machine=$machine;createdUtc=[DateTime]::UtcNow.ToString('o');createdPlan=if ($UltimatePerformance) {[Guid]::NewGuid().ToString()} else {$null};changes=$changes;restartRecommended=$true}
SaveJournal
Write-Host "Recovery journal: $journalPath"
foreach ($entry in $changes) {
    $entry.status='started'
    SaveJournal
    try {
        if (-not (EqualState (Snapshot $entry.name) $entry.before)) {throw 'Setting changed since snapshot.'}
        switch ($entry.name) {
            'pagefile' {if (-not $entry.before.automatic) {SetAutomaticPagefile $true}}
            'compression' {if (-not $entry.before) {SetCompression $true}}
            'scheduling' {WritePriority ([pscustomobject]@{exists=$true;value=38})}
            'power' {
                Power @('/duplicatescheme','e9a42b02-d5df-448d-aa00-03f14749eb61',$journal.createdPlan) | Out-Null
                Power @('/changename',$journal.createdPlan,'OsamkaOS Ultimate Performance') | Out-Null
                Power @('/setactive',$journal.createdPlan) | Out-Null
            }
        }
        $entry.after=Snapshot $entry.name
        $ok=switch ($entry.name) {
            'pagefile' {$entry.after.automatic}
            'compression' {$entry.after -eq $true}
            'scheduling' {$entry.after.exists -and $entry.after.value -eq 38}
            'power' {$entry.after -eq $journal.createdPlan}
        }
        if (-not $ok) {throw 'Requested setting did not verify.'}
        $entry.status='verified'
    } catch {
        $entry.status='failed'
        $entry.error=$_.Exception.Message
        SaveJournal
        throw "Optimization stopped. Review recovery journal $journalPath. A failed operation may have partially changed settings. $($entry.error)"
    }
    SaveJournal
}
$changes | Select-Object name,status,before,after | Format-Table -AutoSize | Out-Host
Write-Host 'Selected configuration verified. Restart before checking actual memory, scheduling or gaming performance.'
