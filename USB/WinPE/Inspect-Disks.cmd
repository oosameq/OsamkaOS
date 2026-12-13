@echo off
setlocal
reg query HKLM\SYSTEM\CurrentControlSet\Control\MiniNT >nul 2>&1
if errorlevel 1 (
  echo Run this inventory only from Windows Setup / WinPE.
  exit /b 1
)
if not exist "%~dp0List-Disks.txt" exit /b 2
echo Read-only disk and volume inventory. No partitions will be changed.
"%SystemRoot%\System32\diskpart.exe" /s "%~dp0List-Disks.txt"
if errorlevel 1 exit /b 3
echo Identify the ESD-USB volume and the intended internal target by size and model.
echo Use Windows Setup to select the target and confirm deletion of its partitions.
exit /b 0
