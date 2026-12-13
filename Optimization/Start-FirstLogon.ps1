#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Manual)
$ErrorActionPreference='Stop'
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2' -or (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT')) {throw 'Expected installed Windows 10 22H2.'}
if (-not [Environment]::UserInteractive) {throw 'Interactive session required.'}
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
if ($sid -in @('S-1-5-18','S-1-5-19','S-1-5-20')) {throw 'Run as the intended desktop user.'}
Write-Host 'OSAMKAOS / FIRST LOGON'
Write-Host 'Experimental post-install configuration. No resident service. Every change is optional.'
$preferred=''
$offerOptimization=$true
$config=Join-Path $PSScriptRoot 'SETUP-CONFIG.json'
if (Test-Path -LiteralPath $config -PathType Leaf) {
    $f=Get-Item -LiteralPath $config
    if (($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $f.Length -gt 16KB) {throw 'Invalid setup config.'}
    $settings=Get-Content -LiteralPath $config -Raw | ConvertFrom-Json
    if ($settings.schema -ne 1 -or $settings.optimize -isnot [bool]) {throw 'Invalid setup config schema.'}
    $preferred=[string]$settings.preferredAccount
    if ($preferred -and ($preferred.Length -gt 20 -or $preferred -ne $preferred.Trim() -or $preferred -match '["/\\\[\]:;|=,+*?<>@\x00-\x1f]' -or $preferred -match '^[. ]+$' -or $preferred.EndsWith('.'))) {throw 'Invalid preferred account.'}
    $offerOptimization=$settings.optimize
}
Write-Host 'Initial sign-in uses normal Windows OOBE. The chosen local account is checked before optimizing.'
if ($preferred) {Write-Host "Preferred local account: $preferred"}
if ((Read-Host 'Type CONFIGURE to continue, or Enter to exit') -cne 'CONFIGURE') {return}
$dir=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('OsamkaOS-firstlogon-'+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
$path=Join-Path $dir 'FIRST-LOGON-REPORT.json'
$report=[pscustomobject]@{schema=1;operation='first-logon';sid=$sid;createdUtc=[DateTime]::UtcNow.ToString('o');steps=@();runtimeVerified=$false}
function SaveReport {
    $tmp=$path+'.tmp'
    $report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $tmp -Encoding UTF8
    if (Test-Path -LiteralPath $path) {[IO.File]::Replace($tmp,$path,$null)} else {[IO.File]::Move($tmp,$path)}
}
function Step([string]$Name,[scriptblock]$Action) {
    $entry=[pscustomobject]@{name=$Name;status='started';error=$null}
    $report.steps+= $entry
    SaveReport
    try {
        & $Action
        $entry.status='returned-check-module-report'
    } catch {
        $entry.status='failed-or-cancelled'
        $entry.error=$_.Exception.Message
        Write-Warning $entry.error
    }
    SaveReport
}
SaveReport
Write-Host "Session report: $path"
if ($preferred) {
    Import-Module Microsoft.PowerShell.LocalAccounts -ErrorAction Stop
    $account=@(Get-LocalUser | Where-Object Name -eq $preferred)
    if (-not $account.Count) {
        if ((Read-Host "Create local account $preferred now? Type YES") -ceq 'YES') {
            Step 'local-account' {
                $encoded=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes($preferred)).Replace('-','')
                $ps=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
                $script=Join-Path $PSScriptRoot 'New-OsamkaLocalUser.ps1'
                $args=@('-NoLogo','-NoProfile','-File',('"{0}"' -f $script),'-NameHex',$encoded,'-Apply')
                $p=Start-Process -FilePath $ps -ArgumentList $args -Verb RunAs -Wait -PassThru
                if ($p.ExitCode -ne 0) {throw "Account module exit code $($p.ExitCode)."}
                $verified=@(Get-LocalUser | Where-Object {$_.Name -eq $preferred -and $_.Enabled})
                if ($verified.Count -ne 1) {throw 'Preferred local account was not verified.'}
                Write-Host "Local account verified: $($verified[0].Name)"
            }
        }
        $account=@(Get-LocalUser | Where-Object Name -eq $preferred)
    }
    if ($account.Count -ne 1 -or -not $account[0].Enabled -or $account[0].SID.Value -ne $sid) {
        Write-Host 'Sign in to the intended enabled local account and reopen the optimizer via OsamkaOS Control (Windows\OsamkaOS). Existing accounts are not renamed or deleted.'
        Write-Host 'No optimization was applied to the wrong user.'
        return
    }
    $report.steps += [pscustomobject]@{name='local-account-check';status='verified';error=$null}
    SaveReport
}
if (-not $offerOptimization -and -not $Manual) {
    Write-Host 'Automatic first-logon optimization was not selected. To configure manually, use Control or the individual modules.'
    return
}
$flags=@()
if ((Read-Host 'Enable automatic pagefile management? Type YES') -ceq 'YES') {$flags+='-SystemManagedPagefile'}
if ((Read-Host 'Enable memory compression? Type YES') -ceq 'YES') {$flags+='-MemoryCompression'}
if ((Read-Host 'Prefer foreground programs in CPU scheduling? Type YES') -ceq 'YES') {$flags+='-ProgramsScheduling'}
if ((Read-Host 'Select Ultimate Performance (higher power/heat possible)? Type YES') -ceq 'YES') {$flags+='-UltimatePerformance'}
if ($flags.Count) {
    Step 'machine-performance' {
        $script=Join-Path $PSScriptRoot 'Set-PerformanceProfile.ps1'
        $ps=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        # No execution-policy override. UAC is required for machine changes.
        $args=@('-NoLogo','-NoProfile','-File',('"{0}"' -f $script))+$flags+@('-Apply')
        $p=Start-Process -FilePath $ps -ArgumentList $args -Verb RunAs -Wait -PassThru
        if ($p.ExitCode -ne 0) {throw "Performance module exit code $($p.ExitCode). Check its recovery journal."}
    }
}
$user=@{}
if ((Read-Host 'Reduce selected visual effects? Type YES') -ceq 'YES') {$user.VisualPerformance=$true}
if ((Read-Host 'Restrict applicable Store apps in background? Type YES') -ceq 'YES') {$user.LimitBackgroundApps=$true}
if ((Read-Host 'Apply selected privacy preferences? Type YES') -ceq 'YES') {$user.Privacy=$true}
if ((Read-Host 'Apply curated WinUtil privacy preferences? Type YES') -ceq 'YES') {$user.WinUtilPrivacy=$true}
if ($user.Count) {
    Step 'current-user-profile' {
        & (Join-Path $PSScriptRoot 'Set-UserProfile.ps1') @user -Apply
    }
}
Write-Host 'Chrome, OneDrive, Edge and BitLocker remain separate manual tools. No automatic app removal or decryption.'
Write-Host 'Review the recovery journals in ProgramData and LocalAppData. Restart or sign out when appropriate.'
Write-Host 'A returned module is not proof of completed optimization; check its own journal for verified settings.'
Write-Host "Session report: $path"
