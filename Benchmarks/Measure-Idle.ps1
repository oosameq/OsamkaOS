#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('Baseline','Optimized')][string]$Stage,
    [Parameter(Mandatory=$true)][string]$OutputDirectory,
    [Parameter(Mandatory=$true)][ValidatePattern('^[A-Za-z0-9_-]{1,40}$')][string]$Experiment,
    [ValidateRange(10,120)][int]$Samples=30,
    [ValidateRange(1,10)][int]$IntervalSeconds=2
)
$ErrorActionPreference='Stop'
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2') {throw 'Expected Windows 10 22H2.'}
$dir=Get-Item -LiteralPath $OutputDirectory
if (-not $dir.PSIsContainer -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Choose an existing regular output directory.'}
$path=Join-Path $dir.FullName "$Experiment-$Stage-$([Guid]::NewGuid().ToString('N')).json"
$cs=Get-CimInstance Win32_ComputerSystem
$cpu=@(Get-CimInstance Win32_Processor | Select-Object Name,NumberOfCores,NumberOfLogicalProcessors)
$gpu=@(Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion)
$ram=[long]$cs.TotalPhysicalMemory
$schemeText=(& "$env:SystemRoot\System32\powercfg.exe" /getactivescheme | Out-String)
if ($LASTEXITCODE -ne 0) {throw 'Cannot determine power scheme.'}
$scheme=[regex]::Match($schemeText,'(?i)[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}').Value
if (-not $scheme) {throw 'No power scheme identifier.'}
Write-Host 'Use the same hardware, drivers, power source, display settings and idle conditions for both runs.'
Write-Host 'Wait at least five minutes after sign-in. Close games and unrelated applications. Do not stop security services.'
if ((Read-Host 'Type SAMPLE to start idle measurement') -cne 'SAMPLE') {return}
$rows=@()
for ($i=0;$i -lt $Samples;$i++) {
    $mem=Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
    $proc=Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'"
    $system=Get-CimInstance Win32_PerfFormattedData_PerfOS_System
    if ($null -eq $mem.AvailableBytes -or $null -eq $proc.PercentProcessorTime -or $null -eq $system.Processes) {throw 'Missing performance counters; no report produced.'}
    $rows+=[pscustomobject]@{
        timestampUtc=[DateTime]::UtcNow.ToString('o')
        availableRamBytes=[long]$mem.AvailableBytes
        committedBytes=[long]$mem.CommittedBytes
        cpuPercent=[double]$proc.PercentProcessorTime
        processCount=[int]$system.Processes
    }
    if ($i -lt ($Samples-1)) {Start-Sleep -Seconds $IntervalSeconds}
}
$report=[pscustomobject]@{
    schema=1
    kind='osamka-idle-sample'
    experiment=$Experiment
    stage=$Stage
    createdUtc=[DateTime]::UtcNow.ToString('o')
    windowsBuild="$($os.CurrentBuildNumber).$($os.UBR)"
    edition=$os.EditionID
    hardware=[pscustomobject]@{manufacturer=$cs.Manufacturer;model=$cs.Model;ramBytes=$ram;cpu=$cpu;gpu=$gpu}
    activePowerScheme=$scheme
    intervalSeconds=$IntervalSeconds
    sampleCount=$Samples
    samples=$rows
}
$report | ConvertTo-Json -Depth 7 | Set-Content -LiteralPath $path -Encoding UTF8
Write-Host "Idle sample report: $path"
Write-Host 'No game FPS or frametime measured. No settings modified.'
