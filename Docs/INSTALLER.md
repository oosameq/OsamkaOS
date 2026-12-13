# Specification 0.1.0-alpha

Seven stages: welcome, Windows 10 22H2 Home/Pro (own ISO, latest security and quality updates opt-in), local account name, optimization, verification, Control and personalization, finish. Fullscreen borderless Polish native UI; accessible navigation; cancel without changes. First milestone is a non-destructive configuration planner, not yet an OS installer.

Offline phase: verify ISO, select image index, validate offline CurrentBuild=19045 and DisplayVersion=22H2, integrate applicable Microsoft packages and dependencies using DISM, preserve WinRE/servicing, remove allowlisted provisioned apps, generate media with ADK. First-logon phase: explicit consent, supported local account, reversible RAM/pagefile, visual effects plus font smoothing, processor scheduling, optional Ultimate Performance, startup and background app restrictions, Chrome from verified publisher, individual app removals. Store/Edge and encryption require compatibility checks and explicit choice. Preserve WebView2 when needed, do not disable essential processes or security. WinUtil MIT code may be reviewed and adapted with notices; no network script execution. O&O license review before distribution.

Control stores actual outcomes, backup values, errors, restart requirements and release version. No resident service. Update packages fetched separately from Microsoft; app releases separate. SHA-1 legacy identification only, SHA-256 and signature for security. Never claim fully patched until actual build and .NET status verified after reboot. Test BIOS/UEFI boot, install and rollback in VM.

## ISO source and USB milestone

The native file picker accepts an existing .iso. Full source SHA-256 verification is required by the USB helper; current pinned source is Microsoft's Polish x64 v1 ISO. The update download button caches the LCU and two mutually exclusive .NET packages under LocalAppData/OsamkaOS/Updates/19045.7943. Transfer hashes are not proof of publisher identity; the download receipt must not be used directly as a trusted servicing plan. Prerequisites and ESU entitlement still need checking. No update bytes in Git history.

USB mode invokes Prepare-InstallUSB.ps1 on an explicitly selected empty FAT32 USB disk, with UAC and typed confirmation. It checks disk identity, rejects boot/system disks, copies original media and splits oversized WIM files for FAT32; oversized ESD is rejected. No format, partition delete, or unattended all-disk wipe. The user boots Windows Setup in UEFI and chooses the intended internal disk; native Windows Setup creates GPT partitions on unallocated space. Back up files first and disconnect unrelated disks. ESD-USB is a volume label, not a deployment engine. Stock media only at this stage; offline updates and OsamkaOS first-logon configuration have not been integrated into the USB build. No boot test yet.

## Theme milestone

The installer loads an optional local `Assets/cs16-background.jpg` beside `OsamkaOS.exe` (1280x720 recommended, maximum 2 MiB and 4096x4096). The supplied CS 1.6 WebM can be converted to a static frame with `ffmpeg -ss 1 -i cbble720p.webm -frames:v 1 -vf scale=1280:-2 -q:v 3 cs16-background.jpg`. No video player or background process is needed. Use only assets you have rights to distribute. The image is not committed; place it in the Assets folder manually. Without it, the installer uses its navy fallback. The scene now uses Direct2D/DirectWrite with a WIC image converter, with GDI+ and GDI text as fallback. Native input controls and owner-drawn push buttons remain Win32. The scene uses double buffering, a progress line and a short heading transition that respects the Windows client-area animation setting. CI compiles the new renderer; visual/keyboard runtime testing remains pending. Build packaging creates an Assets directory and includes a local background only if it is present in the source tree. No third-party artwork is committed. The installer remains a configuration planner.

## Read-only ISO inspection

The new Sprawdz ISO button opens USB/Inspect-ISO.ps1 with the selected Home or Pro edition and UAC. It validates the local source size (6032025600 bytes) and pinned SHA-256, computes legacy SHA-1, mounts the ISO read-only, verifies boot files, and enumerates image indexes using DISM metadata. Exact edition IDs Core and Professional with x64 architecture are supported; N and other variants are not automatically substituted. The JSON inventory is printed in the console, not persisted as a trusted plan. The ISO is dismounted in finally; no image servicing or partition changes are made. The installer does not yet consume inspection results automatically; the button is a manual diagnostic, not an installation gate. Full offline registry verification and image servicing remain pending. Run on a Windows machine with DISM and local source media.

## Isolated WIM builder

USB/Build-InstallImage.ps1 creates a new, uniquely named work directory inside an existing local NTFS directory with at least 30 GiB free. It refuses an unrecognized ISO and verifies source SHA-256 before and after the build. Default is preview only; -Apply and confirmation are required. Example from an elevated Windows PowerShell console:

    .\USB\Build-InstallImage.ps1 -SourceIso 'D:\Win10_22H2_Polish_x64v1.iso' -Edition Pro -OutputDirectory 'D:\OsamkaWork' -Apply

Optional updates require -PackagePlan pointing to a trusted local servicing plan with independently verified hashes and -ConfirmEsuEntitlement. The download report is not a trusted package plan. No ESU bypass. The builder exports only the chosen edition to index 1, mounts the candidate WIM, verifies offline registry build/edition, optionally invokes the servicing module, inventories packages, commits the mount and writes BUILD-REPORT.json with output SHA-256. Failed runs preserve logs and attempt to discard only their own mount. Treat a directory without a successful build report as incomplete. This is not a bootable ISO/USB, not a fully verified patched image, and now callable through the native UI launcher. No actual OS image build has been tested by CI; CI checks syntax.


## Candidate WIM to ESD-USB

Prepare-InstallUSB.ps1 optionally accepts -BuildReport with a local BUILD-REPORT.json from Build-InstallImage.ps1. The accompanying install.wim must match the report's length, SHA-256, source baseline, single image index, edition and architecture. The report is unsigned: consistency checks are not a publisher signature. Only use your own trusted build.

    .\USB\Prepare-InstallUSB.ps1 -SourceIso 'D:\Win10_22H2_Polish_x64v1.iso' -BuildReport 'D:\OsamkaWork\OsamkaOS-build-<id>\BUILD-REPORT.json' -DriveLetter E -Apply

The script requires an empty FAT32 USB volume and explicit consent (including TEST CANDIDATE for the experimental image). Original setup and boot files are copied; original install.esd/install.wim are excluded when replacing the image. A WIM >=4 GiB is split using DISM; split output sizes are checked, and a receipt records output hashes. Free-space check is conservative (ISO bytes + candidate bytes + 128 MiB). No partition formatting or deletion is performed. The candidate mode is now accessible via the C++ Buduj + USB button. Stock mode remains available by directly running Prepare-InstallUSB.ps1 without BuildReport. No first-logon optimizations, actual boot test, or final servicing verification yet. CI validates syntax only.

## Native deployment launcher and WinPE selection

On the system screen, Buduj obraz WIM starts a build-only workflow and Buduj + USB starts build followed by candidate media preparation (USB checkbox must be selected). Both pass the selected ISO, edition and update choice to USB/Start-Deployment.ps1 under UAC. The elevated console asks for the existing NTFS work directory, and if updates are selected, the trusted package plan and ESU confirmation. No silent unpatched fallback. A successful build returns exactly one report path; otherwise USB preparation does not start. All operations retain explicit confirmation. The native wizard is not yet a live progress monitor and does not automatically advance based on console results.

The USB includes OsamkaOS/WinPE/Inspect-Disks.cmd, List-Disks.txt and README.txt. The helper is deliberately read-only (list disk, list volume); CI enforces that command list. It runs only in WinPE. The user selects the intended internal disk in Windows Setup after reboot, confirms deletion of its partitions, and installs to unallocated space; Windows Setup creates GPT partitions automatically when booted in UEFI mode. No unattended all-disk wipe, no persisted disk numbers, no custom destructive WinPE code. This uses standard Windows Setup instead of requiring additional WinPE PowerShell components. Disconnect unrelated disks and back up data first. No hardware/VM boot test yet.


## Optimization Engine milestone 1

The WIM builder accepts -DebloatApps and optional -RemoveXboxApps. Start-Deployment.ps1 requests explicit DEBLOAT and separate XBOX confirmation. Optimization/Remove-OfflineApps.ps1 uses exact provisioned package display names, a healthy writable offline DISM mount, preview by default, verified removal and APPX-REPORT.json in the work directory. On failure the builder attempts to discard its candidate mount. Reports describe provisioned apps, not every file or per-user registration. Keep Microsoft Store, dependency frameworks, Gaming Services and XboxIdentityProvider; Xbox UI removal can affect overlays and Game Pass. No indiscriminate wildcard removal. Restore removed provisioned apps by rebuilding from the untouched ISO or reinstalling applicable trusted packages; immediate automatic restoration is not implemented.

Optimization/New-OsamkaLocalUser.ps1 is a separate manual post-install tool for an already installed Windows 10 22H2 x64. It defaults to preview and standard user, refuses existing accounts, requires explicit Apply and computer-name confirmation, prompts for a nonempty SecureString password, uses language-independent group SIDs, creates disabled first and enables only after membership verification. It does not configure OOBE, autologon or store passwords. Optional Administrator switch explicitly requests administrator membership. Use the native Windows OOBE for the initial account until account-name handoff is implemented; the C++ account field is still a plan. Neither module has yet been runtime-tested. CI checks syntax and packages both scripts.


## Performance profile milestone

Optimization/Set-PerformanceProfile.ps1 supports explicit switches SystemManagedPagefile, MemoryCompression, ProgramsScheduling and UltimatePerformance. Preview is default. It runs only on installed Windows 10 22H2 x64, requires elevation and typed computer-name confirmation. It creates a new administrator/SYSTEM-only recovery journal in ProgramData before changing settings, records each operation before/after, stops on failure, and verifies configured values. Manual pagefile layouts other than supported drive-root pagefile.sys entries are refused. Custom pagefile sizing is not yet implemented. Foreground scheduling uses Win32PrioritySeparation DWORD 38 (0x26); no realtime priority or timer tweaks. Ultimate Performance is duplicated with a new GUID, not imposed on unsupported systems. It may increase consumption/heat; no FPS gain is claimed.

    .\Optimization\Set-PerformanceProfile.ps1 -SystemManagedPagefile -MemoryCompression -ProgramsScheduling -UltimatePerformance
    .\Optimization\Set-PerformanceProfile.ps1 -SystemManagedPagefile -MemoryCompression -ProgramsScheduling -UltimatePerformance -Apply
    .\Optimization\Set-PerformanceProfile.ps1 -Restore 'C:\ProgramData\OsamkaOS-performance-<id>\PERFORMANCE-REPORT.json' -Apply

Restore checks the machine and schema, restores verified operations only if current state still matches the recorded after-state, and reports conflicts or incomplete operations. It retains the duplicated power plan rather than deleting it. A failed operation may have partially changed settings; inspect the journal and recover manually if necessary. A reboot and runtime validation are required. No service is installed. No automatic first-logon integration or Control UI integration yet. CI validates syntax, not actual hardware performance.


## User profile milestone

Optimization/Set-UserProfile.ps1 supports VisualPerformance, LimitBackgroundApps and Privacy. Run in the intended interactive user account, not under SYSTEM or another administrator account. It defaults to preview, requires Apply and typed confirmation, writes only allowlisted HKCU DWORD values, and stores a per-user recovery journal in LocalAppData before changes. Restore validates machine, SID, allowed values and current state, preserves conflicting preferences, and reports incomplete restoration. Sign out and back in after changes. The visual profile sets selected preferences but does not yet configure every individual visual effect or font smoothing; use Windows Performance Options to finish that configuration. BackgroundAccessApplications affects applicable Store apps and may affect notifications; it does not stop arbitrary Win32 processes or disable system services. No Defender, firewall, Windows Update or network policy changes. Registry readback does not establish effective runtime behavior. These are native selected preferences, not imported WinUtil or O&O code. Full first-logon and Control integration remain pending.


## Application and encryption milestone

Remove-SupportedApplication.ps1 -Application OneDrive or Edge inventories uninstall registrations, and with -Apply opens the supported Windows Apps & Features interface. The user must confirm uninstall in Windows and then return to the console to inspect registrations. No forced Edge removal, region spoofing, folder deletion, arbitrary uninstall registry command execution or removal of WebView2 Runtime. OneDrive sync and offline file availability must be checked first. Registration absence is not proof of total removal across profiles.

Manage-BitLocker.ps1 defaults to inventory without displaying recovery secrets. -MountPoint C: -Apply requests decryption of a single explicitly selected unlocked, fully encrypted fixed volume, only after backups and typed confirmation. No deletion of encryption components, no clearing auto-unlock keys, no automatic decryption during Windows setup. Home/device encryption or unsupported configurations may require Windows settings. Decryption weakens data-at-rest protection; verify fully decrypted/0 percent before claiming completion. No automatic re-encryption or permanent guarantee of disabled encryption.

Install-Chrome.ps1 -MsiPath <local MSI> previews signature, publisher, product name and x64 MSI template. -Apply requires confirmation, stages the MSI in a restricted fresh ProgramData directory, rechecks signature/hash, invokes Windows Installer and records result. Obtain the MSI from https://chromeenterprise.google/download/ . No bundled third-party binaries, no arbitrary download-and-execute, no suppression of browser updates. MSI metadata and signature checks may fail closed; actual Chrome package and installation runtime tests remain pending. A detected chrome.exe is not proof of successful browser launch.

All three modules are manual post-install tools, not yet invoked automatically by the native installer. CI checks syntax only.
