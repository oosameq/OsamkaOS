# OsamkaOS V2

Experimental Windows 10 22H2 x64 gaming-oriented setup and optimization toolkit. OsamkaOS is not a Windows distribution: users supply their own licensed original Microsoft ISO.

## Alpha functionality

- Native C++ setup and Control applications, with a single-file bootstrapper.
- Offline image preparation, optional applicable ESU servicing and optional USB preparation.
- Local account configuration after standard Windows OOBE.
- Optional Appx cleanup, supported application removal, signed Chrome MSI installation and reversible performance/user preferences.
- Local operation and recovery reports, plus installed-system verification.

The original ISO is not distributed. No activation or ESU bypass, background OsamkaOS service or unattended disk wipe. Windows security and servicing components are preserved by default. Some settings require administrative rights and explicit confirmation. BitLocker decryption is optional and reduces protection at rest; do not select it without a separate backup and recovery-key backup.

## Downloads

[GitHub Actions builds](https://github.com/oosameq/OsamkaOS/actions) contain an experimental unsigned single EXE and a portable archive. These are development artifacts, not a fully validated stable release. The single EXE extracts modules to a new protected Program Files directory. Actual Windows installation, USB boot and rollback have not yet been validated. Do not treat compilation success as an installation test.

## Code signing policy

SignPath Foundation application is planned, not approved. No current release is represented as signed by SignPath. The project owner, [oosameq](https://github.com/oosameq), is the repository maintainer; signing roles, MFA and approval policy must be confirmed before a production signing request. The project will require manual release approval and source-linked CI artifacts. See [SignPath terms](https://signpath.org/terms).

## Privacy and removal

OsamkaOS operation reports stay on the local device; no OsamkaOS telemetry upload is implemented. Optional downloads and external pages contact Microsoft, Google or GitHub when explicitly selected. Windows and third-party products have their own privacy policies. Do not publish local reports containing user or device identifiers.

See [installer instructions](Docs/INSTALLER.md) for workflow, limitations and rollback. To remove the portable application, close it and delete its own extracted package directory; do not delete the installed Windows or personal files. Review and restore recorded settings in Control first where supported. App removal and encryption changes are not universally reversible; a complete system restore requires an appropriate backup or original Windows reinstall. No claim of complete automatic uninstallation is made.

## License

Original OsamkaOS code is licensed under [MIT](LICENSE). Third-party notices remain applicable (see [WinUtil license](Optimization/WinUtil-LICENSE.txt)). The license does not grant rights to Microsoft Windows, Google Chrome, O&O software, Counter-Strike artwork, or other separately obtained third-party material. No proprietary ISO, browser MSI or O&O executable is distributed.
