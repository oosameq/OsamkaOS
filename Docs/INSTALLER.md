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

Optional updates require -PackagePlan pointing to a trusted local servicing plan with independently verified hashes and -ConfirmEsuEntitlement. The download report is not a trusted package plan. No ESU bypass. The builder exports only the chosen edition to index 1, mounts the candidate WIM, verifies offline registry build/edition, optionally invokes the servicing module, inventories packages, commits the mount and writes BUILD-REPORT.json with output SHA-256. Failed runs preserve logs and attempt to discard only their own mount. Treat a directory without a successful build report as incomplete. This is not a bootable ISO/USB, not a fully verified patched image, and not yet connected to the native UI. No actual OS image build has been tested by CI; CI checks syntax.


## Candidate WIM to ESD-USB

Prepare-InstallUSB.ps1 optionally accepts -BuildReport with a local BUILD-REPORT.json from Build-InstallImage.ps1. The accompanying install.wim must match the report's length, SHA-256, source baseline, single image index, edition and architecture. The report is unsigned: consistency checks are not a publisher signature. Only use your own trusted build.

    .\USB\Prepare-InstallUSB.ps1 -SourceIso 'D:\Win10_22H2_Polish_x64v1.iso' -BuildReport 'D:\OsamkaWork\OsamkaOS-build-<id>\BUILD-REPORT.json' -DriveLetter E -Apply

The script requires an empty FAT32 USB volume and explicit consent (including TEST CANDIDATE for the experimental image). Original setup and boot files are copied; original install.esd/install.wim are excluded when replacing the image. A WIM >=4 GiB is split using DISM; split output sizes are checked, and a receipt records output hashes. Free-space check is conservative (ISO bytes + candidate bytes + 128 MiB). No partition formatting or deletion is performed. The new candidate mode is currently available via PowerShell; the C++ button still launches stock-media mode. No first-logon optimizations, actual boot test, or final servicing verification yet. CI validates syntax only.
