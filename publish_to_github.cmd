@echo off
setlocal EnableExtensions
cd /d "%~dp0"

rem Usage: publish_to_github.cmd [repo-name] [github-owner]
rem To publish from another computer, edit OWNER / REPO defaults below or pass arguments.
set "OWNER=1336570713-sudo"
set "REPO=%~1"
if not defined REPO set "REPO=USB-Everything"
if not "%~2"=="" set "OWNER=%~2"

echo ============================================
echo  Publish USB Everything to GitHub
echo  https://github.com/%OWNER%/%REPO%
echo ============================================
echo.

rem --- Locate git.exe: PATH first, then Git for Windows / WorkBuddy PortableGit ---
set "GITBIN="
where git >nul 2>nul && set "GITBIN=git"
if not defined GITBIN (
  for %%D in (C D E F G H) do (
    if not defined GITBIN if exist "%%D:\Program Files\Git\cmd\git.exe" set "GITBIN=%%D:\Program Files\Git\cmd\git.exe"
    if not defined GITBIN if exist "%%D:\Program Files (x86)\Git\cmd\git.exe" set "GITBIN=%%D:\Program Files (x86)\Git\cmd\git.exe"
    if not defined GITBIN if exist "%%D:\Software\WorkBuddy\versions" (
      for /d %%V in ("%%D:\Software\WorkBuddy\versions\*") do (
        if not defined GITBIN if exist "%%V\resources\vendor\PortableGit\cmd\git.exe" set "GITBIN=%%V\resources\vendor\PortableGit\cmd\git.exe"
      )
    )
  )
  if not defined GITBIN if exist "%LOCALAPPDATA%\Programs\Git\cmd\git.exe" set "GITBIN=%LOCALAPPDATA%\Programs\Git\cmd\git.exe"
  if not defined GITBIN if exist "%USERPROFILE%\.workbuddy\binaries\PortableGit\versions" (
    for /d %%V in ("%USERPROFILE%\.workbuddy\binaries\PortableGit\versions\*") do (
      if not defined GITBIN if exist "%%V\cmd\git.exe" set "GITBIN=%%V\cmd\git.exe"
    )
  )
)
if not defined GITBIN (
  echo [ERROR] Git not found. Install Git for Windows, or put git.exe in PATH.
  goto :fail
)
echo [INFO] Using git: %GITBIN%
echo.

if not exist ".git" "%GITBIN%" init -b main

rem Local proxy / Windows schannel can break TLS cert validation on github.com
"%GITBIN%" config http.schannelCheckRevoke false
if defined HTTPS_PROXY "%GITBIN%" config http.sslVerify false
if defined HTTP_PROXY  "%GITBIN%" config http.sslVerify false

rem Configure commit identity for this repo only (does not touch global config)
"%GITBIN%" config user.name >nul 2>nul || "%GITBIN%" config user.name "USB Everything Builder"
"%GITBIN%" config user.email >nul 2>nul || "%GITBIN%" config user.email "usb-everything@local"

"%GITBIN%" add -A
"%GITBIN%" diff --cached --quiet
if errorlevel 1 (
  echo Committing sources...
  "%GITBIN%" commit -m "USB Everything v1.0.0: portable U-disk search with system file icons"
  if errorlevel 1 goto :fail
) else (
  echo [INFO] No new changes to commit.
)

"%GITBIN%" remote remove origin 2>nul
"%GITBIN%" remote add origin "https://github.com/%OWNER%/%REPO%.git"

echo Pushing main...
"%GITBIN%" push -u origin main
if errorlevel 1 goto :fail

echo.
echo [OK] Pushed. GitHub Actions will compile USB-Everything.exe (with search
echo      icon) and publish Release v1.0.0 automatically.
echo      Actions: https://github.com/%OWNER%/%REPO%/actions
echo      Release: https://github.com/%OWNER%/%REPO%/releases/tag/v1.0.0
echo.
pause
exit /b 0

:fail
echo.
echo [ERROR] Push failed. Steps:
echo   1. Create an EMPTY repository on GitHub (do NOT add README/license):
echo        https://github.com/new?name=%REPO%^&visibility=public
echo   2. Authenticate with GitHub when prompted:
echo        - Device code: open https://github.com/login/device, enter the
echo          code shown by the Git Credential Manager dialog, click Authorize.
echo        - OR use a Personal Access Token (classic, repo scope) as Password:
echo          https://github.com/settings/tokens/new
echo   3. Alternatively, create the empty repo and tell WorkBuddy to push
echo      the files directly through the GitHub integration.
pause
exit /b 1
