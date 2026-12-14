@echo off
rem MonDrive launcher: the execution policy is bypassed for this process only,
rem the machine-wide policy is left unchanged.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0MonDrive.ps1" %*
if errorlevel 1 pause
