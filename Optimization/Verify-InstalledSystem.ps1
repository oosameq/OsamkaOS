#Requires -Version 5.1
[CmdletBinding()]
param([string]$ExpectedAccount)
$ErrorActionPreference='Stop'
# Read-only post-install verification on the actual installed system.
if (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT') {throw 'Run on installed Windows, not WinPE.'}
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$edition=if ($os.EditionID -in @('Core','Professional')) {$os.EditionID} else {'other'}
$checks=@()
$checks+=[pscustomobject]@{name='windows-22h2';status=if ($os.CurrentBuildNumber -eq '19045' -and $os.DisplayVersion -eq '22H2' -and [Environment]::Is64BitOperatingSystem -and $edition -ne 'other') {'verified'} else {'mismatch'};detail="$($os.EditionID) $($os.CurrentBuildNumber).$($os.UBR)"}
if ($ExpectedAccount) {
    try {
        $u=Get-LocalUser -SID $sid -ErrorAction Stop
        $checks+=[pscustomobject]@{name='local-account';status=if ($u.Name -eq $ExpectedAccount -and $u.Enabled) {'verified'} else {'mismatch'};detail='Current account compared with selected account'}
    } catch {$checks+=[pscustomobject]@{name='local-account';status='not-verified';detail='Local account query unavailable'}}
}
foreach ($name in @('OsamkaOSControl.exe','Start-FirstLogon.ps1','Start-GamingControl.ps1','Set-MaintenanceProfile.ps1','Set-OsamkaWallpaper.ps1','Set-OptionalFeatures.ps1','Set-PerformanceProfile.ps1','Set-UserProfile.ps1')) {
    $file=Join-Path $PSScriptRoot $name
    $exists=Test-Path -LiteralPath $file -PathType Leaf
    $checks+=[pscustomobject]@{name=$name;status=if ($exists) {'present'} else {'missing'};detail=if ($exists) {(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash} else {$null}}
}
$checks+=[pscustomobject]@{name='chrome';status=if (Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe') -PathType Leaf) {'present'} else {'not-detected'};detail='File presence only'}
$checks+=[pscustomobject]@{name='boot';status='installed-session-observed';detail='This script ran in an installed Windows session; USB boot path not established'}
# Current observed state, not a performance benchmark or a claim that every target was applied.
function Observe([string]$Name,[scriptblock]$Action) {
    try {[pscustomobject]@{name=$Name;status='observed';detail=(& $Action)}}
    catch {[pscustomobject]@{name=$Name;status='not-verified';detail=$_.Exception.Message}}
}
$checks+=Observe 'memory' {
    $m=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    [pscustomobject]@{totalMiB=[math]::Round($m.TotalVisibleMemorySize/1024);freeMiB=[math]::Round($m.FreePhysicalMemory/1024);processCount=@(Get-Process).Count}
}
$checks+=Observe 'pagefile' {
    $c=Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
    [pscustomobject]@{automatic=[bool]$c.AutomaticManagedPagefile;active=@(Get-CimInstance Win32_PageFileUsage -ErrorAction Stop | Select-Object Name,AllocatedBaseSize,CurrentUsage,PeakUsage)}
}
$checks+=Observe 'memory-compression' {[bool](Get-MMAgent -ErrorAction Stop).MemoryCompression}
$checks+=Observe 'cpu-scheduling' {(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name Win32PrioritySeparation).Win32PrioritySeparation}
$checks+=Observe 'power-plan' {
    $p=& (Join-Path $env:SystemRoot 'System32\powercfg.exe') /getactivescheme
    if($LASTEXITCODE -ne 0){throw 'powercfg failed'}
    $p -join ' '
}
$checks+=Observe 'background-apps' {(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name GlobalUserDisabled).GlobalUserDisabled}
$checks+=Observe 'windows-update-services' {Get-Service wuauserv,BITS,CryptSvc -ErrorAction Stop | Select-Object Name,Status,StartType}
$checks+=Observe 'installed-hotfixes' {Get-HotFix -ErrorAction Stop | Select-Object HotFixID,InstalledOn}
$report=[pscustomobject]@{schema=1;operation='installed-system-verification';createdUtc=[DateTime]::UtcNow.ToString('o');checks=$checks;fullInstallationVerified=$false}
$dir=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('OsamkaOS-verify-'+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
$path=Join-Path $dir 'INSTALL-VERIFICATION.json'
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $path -Encoding UTF8
$checks | Format-Table -AutoSize | Out-Host
Write-Host "Verification receipt: $path"
Write-Host 'This records observed facts, not full setup, rollback, boot media or gaming compatibility.'
