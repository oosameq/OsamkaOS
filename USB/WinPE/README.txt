OSAMKAOS / WINDOWS SETUP (UEFI)

1. Back up files and disconnect internal disks you do not intend to erase.
2. Boot ESD-USB in UEFI mode, not Legacy/CSM.
3. In Windows Setup choose custom installation.
4. Optional: Shift+F10, then run Inspect-Disks.cmd from this folder on the USB. Drive letters may differ in WinPE. The inventory is read-only.
5. Identify the intended internal disk by model and capacity. Never select the USB. If unsure, stop. The installer does not carry disk numbers from the old Windows into WinPE.
6. ONLY for a clean install after backup: in Windows Setup delete partitions of the selected target until it is unallocated space. This destroys data on that disk. Select the unallocated space and click Next. Windows Setup automatically creates GPT/EFI/MSR/Windows/Recovery partitions as appropriate.
7. Other internal disks are not automatically erased or formatted. No unattended all-disk wipe.
8. This candidate is experimental. Test in an isolated VM with a disposable virtual disk before using real hardware.

Microsoft documentation:
https://learn.microsoft.com/windows-hardware/manufacture/desktop/windows-setup-installing-using-the-mbr-or-gpt-partition-style?view=windows-10
