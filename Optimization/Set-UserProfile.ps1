#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [switch]$VisualPerformance,
    [switch]$LimitBackgroundApps,
    [switch]$Privacy,
    [switch]$WinUtilPrivacy,
    [string]$Restore,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2') {throw 'Expected Windows 10 22H2.'}
if (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT') {throw 'Not supported in WinPE.'}
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
if ($sid -in @('S-1-5-18','S-1-5-19','S-1-5-20')) {throw 'Run in the intended interactive user account, not a service account.'}
$machine=[string](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Cryptography').MachineGuid
# Explicit DWORD settings only. No services, security tools, tasks or system processes are disabled.
$definitions=@(
    [pscustomobject]@{id='visual-profile';group='visual';path='Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects';name='VisualFXSetting';value=3},
    [pscustomobject]@{id='font-smoothing';group='visual';spiGet=0x004A;spiSet=0x004B;value=1},
    [pscustomobject]@{id='menu-animation';group='visual';spiGet=0x1002;spiSet=0x1003;value=0},
    [pscustomobject]@{id='combo-animation';group='visual';spiGet=0x1004;spiSet=0x1005;value=0},
    [pscustomobject]@{id='listbox-smooth-scroll';group='visual';spiGet=0x1006;spiSet=0x1007;value=0},
    [pscustomobject]@{id='menu-fade';group='visual';spiGet=0x1012;spiSet=0x1013;value=0},
    [pscustomobject]@{id='selection-fade';group='visual';spiGet=0x1014;spiSet=0x1015;value=0},
    [pscustomobject]@{id='tooltip-animation';group='visual';spiGet=0x1016;spiSet=0x1017;value=0},
    [pscustomobject]@{id='tooltip-fade';group='visual';spiGet=0x1018;spiSet=0x1019;value=0},
    [pscustomobject]@{id='cursor-shadow';group='visual';spiGet=0x101A;spiSet=0x101B;value=0},
    [pscustomobject]@{id='drop-shadow';group='visual';spiGet=0x1024;spiSet=0x1025;value=0},
    [pscustomobject]@{id='client-animation';group='visual';spiGet=0x1042;spiSet=0x1043;value=0},
    [pscustomobject]@{id='window-animation';group='visual';animation=$true;value=0},
    [pscustomobject]@{id='taskbar-animation';group='visual';path='Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced';name='TaskbarAnimations';value=0},
    [pscustomobject]@{id='peek';group='visual';path='Software\Microsoft\Windows\DWM';name='EnableAeroPeek';value=0},
    [pscustomobject]@{id='transparency';group='visual';path='Software\Microsoft\Windows\CurrentVersion\Themes\Personalize';name='EnableTransparency';value=0},
    [pscustomobject]@{id='background-apps';group='background';path='Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications';name='GlobalUserDisabled';value=1},
    # Curated from WinUtil WPFTweaksTelemetry at 7a08b9683b053f75883619d59b4a65645e7b6284; MIT, see WinUtil-LICENSE.txt.
    [pscustomobject]@{id='winutil-ink';group='winutil';path='Software\Microsoft\InputPersonalization';name='RestrictImplicitInkCollection';value=1},
    [pscustomobject]@{id='winutil-text';group='winutil';path='Software\Microsoft\InputPersonalization';name='RestrictImplicitTextCollection';value=1},
    [pscustomobject]@{id='winutil-contacts';group='winutil';path='Software\Microsoft\InputPersonalization\TrainedDataStore';name='HarvestContacts';value=0},
    [pscustomobject]@{id='winutil-track-programs';group='winutil';path='Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced';name='Start_TrackProgs';value=0},
    [pscustomobject]@{id='advertising';group='privacy';path='Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo';name='Enabled';value=0},
    [pscustomobject]@{id='tailored-experiences';group='privacy';path='Software\Microsoft\Windows\CurrentVersion\Privacy';name='TailoredExperiencesWithDiagnosticDataEnabled';value=0},
    [pscustomobject]@{id='suggestions';group='privacy';path='Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';name='SystemPaneSuggestionsEnabled';value=0},
    [pscustomobject]@{id='silent-app-install';group='privacy';path='Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';name='SilentInstalledAppsEnabled';value=0}
)
# Windows SystemParametersInfo: query the live user session, persist only
# explicitly selected flags and broadcast changes. No background process.
function InitializeVisualApi {
    if ('OsamkaVisualApi' -as [type]) {return}
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class OsamkaVisualApi {
    [StructLayout(LayoutKind.Sequential)]
    public struct AnimationInfo { public uint cbSize; public int iMinAnimate; }
    [DllImport("user32.dll", EntryPoint="SystemParametersInfoW", SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool Read(uint action, uint param, out int value, uint flags);
    [DllImport("user32.dll", EntryPoint="SystemParametersInfoW", SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool Write(uint action, uint param, IntPtr value, uint flags);
    [DllImport("user32.dll", EntryPoint="SystemParametersInfoW", SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool Animation(uint action, uint param, ref AnimationInfo value, uint flags);
}
'@
}
function ReadValue($D) {
    if ($D.spiGet -or $D.animation) {
        InitializeVisualApi
        $v=0
        if ($D.animation) {
            $a=New-Object 'OsamkaVisualApi+AnimationInfo'
            $a.cbSize=8
            if (-not [OsamkaVisualApi]::Animation(0x0048,8,[ref]$a,0)) {throw 'Cannot read window animation setting.'}
            $v=$a.iMinAnimate
        } elseif (-not [OsamkaVisualApi]::Read($D.spiGet,0,[ref]$v,0)) {throw "Cannot read visual setting: $($D.id)"}
        return [pscustomobject]@{exists=$true;value=[int]($v -ne 0)}
    }
    $k=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($D.path)
    if (-not $k) {return [pscustomobject]@{exists=$false;value=0}}
    try {
        $exists=$k.GetValueNames() -contains $D.name
        if ($exists -and $k.GetValueKind($D.name) -ne [Microsoft.Win32.RegistryValueKind]::DWord) {throw "Unexpected registry type: $($D.id)"}
        [pscustomobject]@{exists=$exists;value=if ($exists) {[int]$k.GetValue($D.name)} else {0}}
    } finally {$k.Dispose()}
}
function WriteValue($D,$State) {
    if ($D.spiSet -or $D.animation) {
        InitializeVisualApi
        if (-not $State.exists -or $State.value -notin @(0,1)) {throw 'Invalid native visual state.'}
        $v=[int]$State.value
        if ($D.animation) {
            $a=New-Object 'OsamkaVisualApi+AnimationInfo'
            $a.cbSize=8;$a.iMinAnimate=$v
            if (-not [OsamkaVisualApi]::Animation(0x0049,8,[ref]$a,3)) {throw 'Cannot change window animation setting.'}
        } elseif ($D.id -eq 'font-smoothing') {
            if (-not [OsamkaVisualApi]::Write($D.spiSet,$v,[IntPtr]::Zero,3)) {throw 'Cannot change font smoothing.'}
        } else {
            if (-not [OsamkaVisualApi]::Write($D.spiSet,0,[IntPtr]$v,3)) {throw "Cannot change visual setting: $($D.id)"}
        }
        return
    }
    if ($State.exists) {
        $k=[Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($D.path)
        try {$k.SetValue($D.name,[int]$State.value,[Microsoft.Win32.RegistryValueKind]::DWord)} finally {$k.Dispose()}
    } else {
        $k=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($D.path,$true)
        if ($k) {try {$k.DeleteValue($D.name,$false)} finally {$k.Dispose()}}
    }
}
function Same($A,$B) {
    $A.exists -eq $B.exists -and (-not $A.exists -or $A.value -eq $B.value)
}
function SaveJournal {
    $temp=$journalPath+'.tmp'
    $journal | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $temp -Encoding UTF8
    if (Test-Path -LiteralPath $journalPath) {[IO.File]::Replace($temp,$journalPath,$null)}
    else {[IO.File]::Move($temp,$journalPath)}
}
if ($Restore) {
    if ($VisualPerformance -or $LimitBackgroundApps -or $Privacy -or $WinUtilPrivacy) {throw 'Choose restore or optimization, not both.'}
    $f=Get-Item -LiteralPath $Restore
    if ($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $f.Name -ne 'USER-PROFILE-REPORT.json' -or $f.Length -gt 1MB) {throw 'Expected local user profile report.'}
    $journal=Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json
    if ($journal.schema -ne 1 -or $journal.operation -ne 'user-profile' -or $journal.sid -ne $sid -or $journal.machine -ne $machine) {throw 'Report belongs to another user or machine.'}
    $seen=@{}
    foreach ($entry in @($journal.changes)) {
        $d=@($definitions | Where-Object id -eq $entry.id)
        if ($d.Count -ne 1 -or $seen.ContainsKey([string]$entry.id)) {throw 'Unexpected or duplicate entry.'}
        $seen[[string]$entry.id]=$true
        if ($entry.before.exists -isnot [bool] -or $entry.before.value -isnot [int] -or $entry.target.exists -ne $true -or ($entry.target.value -ne $d[0].value -and -not ($entry.id -eq 'visual-profile' -and $entry.target.value -eq 2))) {throw 'Invalid entry state.'}
    }
    $journal.changes | Format-Table id,status,before,target | Out-Host
    if (-not $Apply) {Write-Host 'Restore preview only.';return}
    if (-not $PSCmdlet.ShouldProcess($sid,'Restore user profile values')) {return}
    if ((Read-Host 'Type RESTORE PROFILE') -cne 'RESTORE PROFILE') {throw 'Cancelled.'}
    $conflicts=0
    foreach ($entry in @($journal.changes)) {
        $d=$definitions | Where-Object id -eq $entry.id
        if ($entry.status -notin @('verified','started','failed')) {continue}
        $current=ReadValue $d
        if (Same $current $entry.before) {Write-Host "$($entry.id): already restored";continue}
        if (-not (Same $current $entry.target)) {Write-Warning "$($entry.id): conflict; skipped";$conflicts++;continue}
        WriteValue $d $entry.before
        if (-not (Same (ReadValue $d) $entry.before)) {throw "Restore verification failed: $($entry.id)"}
        Write-Host "$($entry.id): restored"
    }
    Write-Host 'Sign out and back in to refresh the user session. Empty keys created by optimization may remain.'
    if ($conflicts) {throw 'Restore incomplete; conflicting preferences were preserved.'}
    return
}
$groups=@()
if ($VisualPerformance) {$groups+='visual'}
if ($LimitBackgroundApps) {$groups+='background'}
if ($Privacy) {$groups+='privacy'}
if ($WinUtilPrivacy) {$groups+='winutil';Write-Warning 'Selected WinUtil privacy preferences may reduce typing personalization and app recommendations.'}
if (-not $groups.Count) {throw 'Choose at least one profile option.'}
$changes=@(foreach ($d in ($definitions | Where-Object group -in $groups)) {
    [pscustomobject]@{id=$d.id;before=(ReadValue $d);target=[pscustomobject]@{exists=$true;value=$d.value};status='planned';error=$null}
})
$changes | Format-Table id,before,target | Out-Host
if ($VisualPerformance) {Write-Host 'Custom visual profile: selected effects reduced, font smoothing enabled. No blanket disabling of Windows UI effects.'}
if ($LimitBackgroundApps) {Write-Warning 'This user preference may affect background notifications and Store apps; Win32 background processes are not disabled.'}
if (-not $Apply) {Write-Host 'Preview only.';return}
if (-not $PSCmdlet.ShouldProcess($sid,'Apply selected current-user preferences')) {return}
if ((Read-Host 'Type APPLY PROFILE') -cne 'APPLY PROFILE') {throw 'Cancelled.'}
$dir=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('OsamkaOS-profile-'+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
$journalPath=Join-Path $dir 'USER-PROFILE-REPORT.json'
$journal=[pscustomobject]@{schema=1;operation='user-profile';machine=$machine;sid=$sid;createdUtc=[DateTime]::UtcNow.ToString('o');changes=$changes;signOutRecommended=$true}
SaveJournal
Write-Host "Recovery journal: $journalPath"
foreach ($entry in $changes) {
    $d=$definitions | Where-Object id -eq $entry.id
    if (-not (Same (ReadValue $d) $entry.before)) {throw "Value changed since snapshot: $($entry.id)"}
    $entry.status='started'
    SaveJournal
    try {
        WriteValue $d $entry.target
        if (-not (Same (ReadValue $d) $entry.target)) {throw 'Registry verification failed.'}
        $entry.status='verified'
    } catch {
        $entry.status='failed';$entry.error=$_.Exception.Message
        SaveJournal
        throw
    }
    SaveJournal
}
$changes | Format-Table id,status | Out-Host
Write-Host 'Selected registry and native visual settings verified; sign out and back in if needed.'
