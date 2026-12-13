OSAMKAOS / FIRST LOGON (experimental)

The initial Windows account is created normally through Windows OOBE.
An optional one-time HKLM RunOnce entry opens the interactive configurator
when an administrator signs in. It does not apply changes without consent.
No autologon, password storage, resident service or recurring task.

If the console does not open or script policy prevents execution, review the
trusted package and its provenance, then run Start-FirstLogon.ps1 from this
folder in Windows PowerShell under the intended user account, in accordance
with your organization's execution policy. No policy bypass is supplied.
The one-time entry is not retried automatically. Do not use SYSTEM.
Machine changes require UAC and individual confirmations; user settings apply
to the current account. Review each module's own report before reboot.

Additional manual modules: New-OsamkaLocalUser.ps1, Install-Chrome.ps1,
Remove-SupportedApplication.ps1, Manage-BitLocker.ps1, Compare-OOProfile.ps1.
No automatic app uninstall, account creation or decryption.
The scripts are not publisher-signed yet. Test only your own trusted build.
This package has not been runtime-tested in a Windows 10 VM.
