@echo off
rem Runs automatically at the end of the unattended Windows installation.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0enable-ssh.ps1" > "%~dp0enable-ssh.log" 2>&1
exit /b 0
