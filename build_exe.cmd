@echo off
setlocal
title Build USB-Everything.exe

set "SRC=%~dp0"
echo ============================================
echo  Build USB-Everything.exe (native C# launcher)
echo ============================================
echo.

set "CSC="
for %%C in ("%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe" "%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe") do (
  if exist %%~C set "CSC=%%~C"
)
if not defined CSC (
  echo [ERROR] .NET Framework csc.exe not found.
  goto :fail
)
if not exist "%SRC%USB-Everything.ps1" (
  echo [ERROR] USB-Everything.ps1 not found next to this script.
  goto :fail
)

echo [1/2] Generating search icon...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SRC%build_icon.ps1"
if errorlevel 1 goto :fail

echo [2/2] Compiling USB-Everything.exe...
"%CSC%" /nologo /target:winexe /optimize+ /out:"%SRC%USB-Everything.exe" ^
  /r:System.Windows.Forms.dll ^
  /win32icon:"%SRC%assets\app.ico" ^
  /resource:"%SRC%USB-Everything.ps1",USB-Everything.ps1 ^
  "%SRC%Launcher.cs"
if errorlevel 1 goto :fail

echo.
echo [OK] USB-Everything.exe created:
echo   "%SRC%USB-Everything.exe"
for %%F in ("%SRC%USB-Everything.exe") do echo   Size: %%~zF bytes
echo.
echo Copy USB-Everything.exe to your U disk and double-click to launch.
echo The PowerShell core is embedded; settings and index cache stay on the U disk.
echo.
pause
exit /b 0

:fail
echo.
echo [ERROR] Build failed.
pause
exit /b 1
