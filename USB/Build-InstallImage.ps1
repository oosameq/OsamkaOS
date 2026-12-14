#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory=$true)][string]$SourceIso,
    [Parameter(Mandatory=$true)][ValidateSet('Home','Pro')][string]$Edition,
    [Parameter(Mandatory=$true)][string]$OutputDirectory,
    [string]$PackagePlan,
    [switch]$ConfirmEsuEntitlement,
    [switch]$Apply,
    [switch]$PassThru,
    [switch]$DebloatApps,
    [switch]$RemoveXboxApps,
    [switch]$FirstLogon,
    [string]$PreferredAccount
)
$ErrorActionPreference='Stop'
if ($PreferredAccount -and ($PreferredAccount.Length -gt 20 -or $PreferredAccount -ne $PreferredAccount.Trim() -or $PreferredAccount -match '["/\\\[\]:;|=,+*?<>@\x00-\x1f]' -or $PreferredAccount -match '^[. ]+$' -or $PreferredAccount.EndsWith('.'))) {throw 'Invalid preferred account name.'}
$includePayload=[bool]$FirstLogon -or [bool]$PreferredAccount
if ($RemoveXboxApps -and -not $DebloatApps) {throw 'Xbox removal requires explicit Appx debloat selection.'}
Import-Module Dism -ErrorAction Stop
$expected='96aad9e4b20b6e3f5fea40b981263e854f6c879472369d5ce8324aae1f6b7556'
$iso=Get-Item -LiteralPath $SourceIso
if ($iso.PSIsContainer -or ($iso.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $iso.Extension -ne '.iso' -or $iso.Length -ne 6032025600L) {throw 'Expected original Polish x64 v1 ISO.'}
$parent=Get-Item -LiteralPath $OutputDirectory
if (-not $parent.PSIsContainer -or $parent.PSProvider.Name -ne 'FileSystem' -or $parent.FullName -notmatch '^[A-Za-z]:\\') {throw 'Choose an existing local NTFS output directory.'}
for ($p=$parent; $null -ne $p; $p=$p.Parent) {
    if ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Output path must not traverse a junction or symbolic link.'}
}
$letter=$parent.FullName.Substring(0,1)
$vol=Get-Volume -DriveLetter $letter
$part=Get-Partition -DriveLetter $letter
$disk=Get-Disk -Number $part.DiskNumber
if ($vol.FileSystem -ne 'NTFS' -or $disk.BusType -eq 'USB' -or $disk.IsOffline -or $disk.IsReadOnly -or $vol.SizeRemaining -lt 30GB) {throw 'Use a writable local NTFS work volume with at least 30 GiB free; no USB output.'}
if ($PackagePlan) {
    if (-not $ConfirmEsuEntitlement) {throw 'Confirm applicable Windows 10 ESU entitlement before offline update integration.'}
    $plan=Get-Item -LiteralPath $PackagePlan
    if ($plan.PSIsContainer -or ($plan.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $plan.Extension -ne '.json') {throw 'Expected trusted local JSON servicing plan.'}
    $PackagePlan=$plan.FullName
}
Write-Host 'Checking original ISO SHA-256...'
$sourceSha=(Get-FileHash -LiteralPath $iso.FullName -Algorithm SHA256).Hash
if ($sourceSha -ne $expected) {throw 'ISO SHA-256 mismatch.'}
$sourceSha1=(Get-FileHash -LiteralPath $iso.FullName -Algorithm SHA1).Hash
$id=[Guid]::NewGuid().ToString('N')
$work=Join-Path $parent.FullName ('OsamkaOS-build-'+$id)
[pscustomobject]@{source=$iso.FullName;edition=$Edition;output=$work;integrateUpdates=[bool]$PackagePlan;debloatApps=[bool]$DebloatApps;removeXboxApps=[bool]$RemoveXboxApps;firstLogon=[bool]$FirstLogon;sha256=$sourceSha} | Format-List | Out-Host
if (-not $Apply) {Write-Host 'Preview only. No directories created, no images mounted. Repeat with Apply to build an independent WIM.';return}
if (-not $PSCmdlet.ShouldProcess($work,'Create independent Windows image; service only the new WIM')) {return}
# Privileged work files must not inherit user-writable permissions.
$workAcl=New-Object System.Security.AccessControl.DirectorySecurity
$workAcl.SetAccessRuleProtection($true,$false)
$workAcl.SetOwner([System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
foreach ($sid in @('S-1-5-18','S-1-5-32-544','S-1-5-32-545')) {
    $identity=[System.Security.Principal.SecurityIdentifier]::new($sid)
    $rights=if ($sid -eq 'S-1-5-32-545') {[System.Security.AccessControl.FileSystemRights]::ReadAndExecute} else {[System.Security.AccessControl.FileSystemRights]::FullControl}
    $rule=[System.Security.AccessControl.FileSystemAccessRule]::new($identity,$rights,([System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit),[System.Security.AccessControl.PropagationFlags]::None,[System.Security.AccessControl.AccessControlType]::Allow)
    $workAcl.AddAccessRule($rule)
}
[IO.Directory]::CreateDirectory($work,$workAcl) | Out-Null
$mount=Join-Path $work 'Mount'
$scratch=Join-Path $work 'Scratch'
$wim=Join-Path $work 'candidate.wim'
$log=Join-Path $work 'dism.log'
New-Item -ItemType Directory -Path $mount,$scratch | Out-Null
$attached=$false
$mounted=$false
$success=$false
try {
    if ((Get-DiskImage -ImagePath $iso.FullName).Attached) {throw 'Dismount the ISO first.'}
    Mount-DiskImage -ImagePath $iso.FullName -Access ReadOnly | Out-Null
    $attached=$true
    $vols=@(Get-DiskImage -ImagePath $iso.FullName | Get-Volume | Where-Object DriveLetter)
    if ($vols.Count -ne 1) {throw 'Expected one ISO volume.'}
    $root=$vols[0].DriveLetter+':\'
    $images=@('install.wim','install.esd' | ForEach-Object {Join-Path $root "sources\$_"} | Where-Object {Test-Path -LiteralPath $_ -PathType Leaf})
    if ($images.Count -ne 1) {throw 'Expected one install.wim or install.esd.'}
    $editionId=if ($Edition -eq 'Home') {'Core'} else {'Professional'}
    $matches=@(Get-WindowsImage -ImagePath $images[0] | ForEach-Object {
        Get-WindowsImage -ImagePath $images[0] -Index $_.ImageIndex
    } | Where-Object {$_.EditionId -eq $editionId -and [string]$_.Architecture -in @('9','x64','amd64')})
    if ($matches.Count -ne 1) {throw 'Expected exactly one requested x64 edition.'}
    $sourceIndex=[int]$matches[0].ImageIndex
    Export-WindowsImage -SourceImagePath $images[0] -SourceIndex $sourceIndex -DestinationImagePath $wim -CompressionType Max -CheckIntegrity -LogPath $log -ScratchDirectory $scratch | Out-Null
    Dismount-DiskImage -ImagePath $iso.FullName | Out-Null
    $attached=$false
    $exported=@(Get-WindowsImage -ImagePath $wim)
    if ($exported.Count -ne 1 -or $exported[0].ImageIndex -ne 1) {throw 'Unexpected exported image indexes.'}
    Mount-WindowsImage -Path $mount -ImagePath $wim -Index 1 -CheckIntegrity -LogPath $log -ScratchDirectory $scratch | Out-Null
    $mounted=$true
    if ($includePayload) {
        # Only the builder's newly mounted WIM is changed; never the host Windows tree.
        $payload=Join-Path $mount 'Windows\OsamkaOS'
        if (Test-Path -LiteralPath $payload) {throw 'Unexpected existing first-logon payload.'}
        $sourceDir=Join-Path (Split-Path $PSScriptRoot -Parent) 'Optimization'
        $names=@('Start-FirstLogon.ps1','Start-GamingControl.ps1','Set-MaintenanceProfile.ps1','Set-OsamkaWallpaper.ps1','Set-OptionalFeatures.ps1','Set-PerformanceProfile.ps1','Set-UserProfile.ps1','WinUtil-LICENSE.txt','Remove-SupportedApplication.ps1','Manage-BitLocker.ps1','Install-Chrome.ps1','New-OsamkaLocalUser.ps1','Compare-OOProfile.ps1','Install-OsamkaUpdate.ps1','Verify-InstalledSystem.ps1','FIRST-LOGON-README.txt')
        # Users can read the installed scripts but only administrators/SYSTEM can modify them.
        $acl=New-Object System.Security.AccessControl.DirectorySecurity
        $acl.SetAccessRuleProtection($true,$false)
        $acl.SetOwner([System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
        foreach ($sid in @('S-1-5-18','S-1-5-32-544','S-1-5-32-545')) {
            $identity=[System.Security.Principal.SecurityIdentifier]::new($sid)
            $rights=if ($sid -eq 'S-1-5-32-545') {[System.Security.AccessControl.FileSystemRights]::ReadAndExecute} else {[System.Security.AccessControl.FileSystemRights]::FullControl}
            $rule=[System.Security.AccessControl.FileSystemAccessRule]::new($identity,$rights,([System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit),[System.Security.AccessControl.PropagationFlags]::None,[System.Security.AccessControl.AccessControlType]::Allow)
            $acl.AddAccessRule($rule)
        }
        [IO.Directory]::CreateDirectory($payload,$acl) | Out-Null
        foreach ($name in $names) {
            $file=Get-Item -LiteralPath (Join-Path $sourceDir $name)
            if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw "Invalid first-logon source: $name"}
            $dest=Join-Path $payload $name
            Copy-Item -LiteralPath $file.FullName -Destination $dest
            if ((Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash) {throw "First-logon payload mismatch: $name"}
        }
        $config=[pscustomobject]@{schema=1;preferredAccount=$PreferredAccount;optimize=[bool]$FirstLogon}
        $config | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $payload 'SETUP-CONFIG.json') -Encoding UTF8
        $control=Join-Path (Split-Path $PSScriptRoot -Parent) 'OsamkaOSControl.exe'
        if (Test-Path -LiteralPath $control -PathType Leaf) {
            $file=Get-Item -LiteralPath $control
            if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -le 0 -or $file.Length -gt 1MB) {throw 'Invalid Control executable.'}
            $dest=Join-Path $payload 'OsamkaOSControl.exe'
            Copy-Item -LiteralPath $file.FullName -Destination $dest
            if ((Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash) {throw 'Control executable copy mismatch.'}
        } else {Write-Warning 'Control executable absent; use the complete compiled package.'}
    }
    $hive='OsamkaBuild_'+$id
    & "$env:SystemRoot\System32\reg.exe" load "HKLM\$hive" (Join-Path $mount 'Windows\System32\config\SOFTWARE') | Out-Null
    if ($LASTEXITCODE -ne 0) {throw 'Cannot load offline SOFTWARE hive.'}
    try {
        $key=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("$hive\Microsoft\Windows NT\CurrentVersion")
        if (-not $key) {throw 'Missing offline Windows version key.'}
        try {
            $build=[string]$key.GetValue('CurrentBuildNumber')
            $version=[string]$key.GetValue('DisplayVersion')
            $actualEdition=[string]$key.GetValue('EditionID')
            if ($build -ne '19045' -or $version -ne '22H2' -or $actualEdition -ne $editionId) {throw "Unexpected offline OS: $build $version $actualEdition"}
        } finally {$key.Dispose()}
        if ($includePayload) {
            $once=[Microsoft.Win32.Registry]::LocalMachine.CreateSubKey("$hive\Microsoft\Windows\CurrentVersion\RunOnce")
            try {
                if ($once.GetValueNames() -contains 'OsamkaOS.FirstLogon') {throw 'Unexpected existing OsamkaOS RunOnce value.'}
                # No ! prefix: Windows removes this value before executing it.
                $command='"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -WindowStyle Hidden -File "%SystemRoot%\OsamkaOS\Start-GamingControl.ps1"'
                if ($command.Length -gt 260) {throw 'RunOnce command too long.'}
                $once.SetValue('OsamkaOS.FirstLogon',$command,[Microsoft.Win32.RegistryValueKind]::ExpandString)
                if ($once.GetValue('OsamkaOS.FirstLogon',$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) -cne $command) {throw 'RunOnce write did not verify.'}
            } finally {$once.Dispose()}
        }
    } finally {
        & "$env:SystemRoot\System32\reg.exe" unload "HKLM\$hive" | Out-Null
        if ($LASTEXITCODE -ne 0) {throw 'Cannot unload offline registry.'}
    }
    if ($PackagePlan) {
        # Snapshot the explicitly selected plan and packages into the builder-owned directory
        # before elevated DISM consumes them. Recheck every copied package against the plan.
        $planFile=Get-Item -LiteralPath $PackagePlan
        if ($planFile.Length -gt 256KB -or ($planFile.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Invalid package plan file.'}
        $raw=[IO.File]::ReadAllBytes($planFile.FullName)
        if ($raw.Length -gt 256KB) {throw 'Package plan too large.'}
        $localPlan=[Text.Encoding]::UTF8.GetString($raw).TrimStart([char]0xFEFF) | ConvertFrom-Json
        $entries=@($localPlan.packages)
        if ($entries.Count -lt 2 -or $entries.Count -gt 4) {throw 'Unexpected package count.'}
        $stage=Join-Path $work 'VerifiedPackages'
        New-Item -ItemType Directory -Path $stage | Out-Null
        $seen=@{}
        foreach ($entry in $entries) {
            $name=[string]$entry.file
            if ($name -notmatch '^[A-Za-z0-9_-]+\.(msu|cab)$' -or $name -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])\.' -or $seen.ContainsKey($name) -or $entry.sha256 -notmatch '^[a-fA-F0-9]{64}$') {throw 'Invalid or duplicate package filename.'}
            $seen[$name]=$true
            $source=Get-Item -LiteralPath (Join-Path $planFile.DirectoryName $name)
            if ($source.PSIsContainer -or ($source.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $source.Length -le 0 -or $source.Length -gt 4GB) {throw 'Invalid package file.'}
            $destination=Join-Path $stage $name
            Copy-Item -LiteralPath $source.FullName -Destination $destination
            if ((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -ne $entry.sha256) {throw "Staged package hash mismatch: $name"}
        }
        $PackagePlan=Join-Path $stage 'PACKAGE-PLAN.json'
        [IO.File]::WriteAllBytes($PackagePlan,$raw)
        & (Join-Path (Split-Path $PSScriptRoot -Parent) 'Updates\Apply-OfflineUpdates.ps1') -MountPath $mount -PackagePlan $PackagePlan -Apply -Confirm:$false | Out-Host
    }
    $appReport=$null
    if ($DebloatApps) {
        $appReport=& (Join-Path (Split-Path $PSScriptRoot -Parent) 'Optimization\Remove-OfflineApps.ps1') -MountPath $mount -RemoveXboxApps:$RemoveXboxApps -Apply -Confirm:$false
        $appReport | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $work 'APPX-REPORT.json') -Encoding UTF8
    }
    $packages=@(Get-WindowsPackage -Path $mount | Select-Object PackageName,PackageState,ReleaseType)
    $packages | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $work 'packages.json') -Encoding UTF8
    Dismount-WindowsImage -Path $mount -Save -CheckIntegrity -LogPath $log -ScratchDirectory $scratch | Out-Null
    $mounted=$false
    if ((Get-FileHash -LiteralPath $iso.FullName -Algorithm SHA256).Hash -ne $sourceSha) {throw 'Original ISO changed during build.'}
    $final=Join-Path $work 'install.wim'
    Move-Item -LiteralPath $wim -Destination $final
    $report=[pscustomobject]@{
        schema=1
        sourceSha256=$sourceSha
        sourceSha1Legacy=$sourceSha1
        sourceIndex=$sourceIndex
        outputIndex=1
        edition=$Edition
        offlineBuild=$build
        displayVersion=$version
        updatesSubmitted=[bool]$PackagePlan
        firstLogonConfigured=$includePayload
        preferredAccountConfigured=[bool]$PreferredAccount
        optimizationPromptConfigured=[bool]$FirstLogon
        debloatApplied=[bool]$DebloatApps
        appxRemoved=if ($appReport) {@($appReport.results | Where-Object status -eq 'removed').Count} else {0}
        finalBuildVerified=$false
        bootVerified=$false
        image='install.wim'
        imageBytes=(Get-Item -LiteralPath $final).Length
        imageSha256=(Get-FileHash -LiteralPath $final -Algorithm SHA256).Hash
    }
    $report | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $work 'BUILD-REPORT.json') -Encoding UTF8
    $success=$true
    $report | Format-List | Out-Host
    Write-Host "Candidate WIM created: $final. Not bootable media; no live Windows or disk partitions modified."
    if ($PassThru) {Join-Path $work 'BUILD-REPORT.json'}
} finally {
    if ($mounted) {
        try {Dismount-WindowsImage -Path $mount -Discard -LogPath $log -ScratchDirectory $scratch | Out-Null}
        catch {Write-Warning "Could not discard own mount: $mount. Review DISM log; do not delete the mounted folder."}
    }
    if ($attached) {Dismount-DiskImage -ImagePath $iso.FullName -ErrorAction Continue | Out-Null}
    if (-not $success) {Write-Warning "Build incomplete. Do not deploy files in $work. Logs retained for diagnosis."}
}
