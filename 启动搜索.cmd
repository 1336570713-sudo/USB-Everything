@echo off
set "APPDIR=%~dp0"
powershell.exe -NoProfile -Sta -ExecutionPolicy Bypass -WindowStyle Hidden -File "%APPDIR%USB-Everything.ps1"
