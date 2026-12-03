@echo off
rem Выполняется автоматически в конце unattended-установки Windows.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0enable-ssh.ps1" > "%~dp0enable-ssh.log" 2>&1
exit /b 0
