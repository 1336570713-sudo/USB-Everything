@echo off
setlocal EnableExtensions
cd /d "%~dp0"

rem Push using a Personal Access Token without opening any browser / OAuth dialog.
rem Usage: publish_with_token.cmd [repo-name] [github-owner]
set "OWNER=1336570713-sudo"
set "REPO=%~1"
if not defined REPO set "REPO=USB-Everything"
if not "%~2"=="" set "OWNER=%~2"

echo ============================================
echo  Push USB Everything with GitHub Token
echo  https://github.com/%OWNER%/%REPO%
echo ============================================
echo.
echo If you don't have a token yet, open in your browser:
echo   https://github.com/settings/tokens/new
echo Choose: Note=USB-Everything, Expiration=90 days, check [repo], Generate token.
echo Copy the ghp_... / github_pat_... string and paste below.
echo.

set "TOKEN="
set /p "TOKEN=Paste GitHub token: "
if not defined TOKEN (
  echo [ERROR] No token entered.
  pause
  exit /b 1
)

rem --- Locate git.exe ---
set "GITBIN="
where git >nul 2>nul && set "GITBIN=git"
if not defined GITBIN (
  for %%D in (C D E F G H) do (
    if not defined GITBIN if exist "%%D:\Program Files\Git\cmd\git.exe" set "GITBIN=%%D:\Program Files\Git\cmd\git.exe"
    if not defined GITBIN if exist "%%D:\Software\WorkBuddy\versions" (
      for /d %%V in ("%%D:\Software\WorkBuddy\versions\*") do (
        if not defined GITBIN if exist "%%V\resources\vendor\PortableGit\cmd\git.exe" set "GITBIN=%%V\resources\vendor\PortableGit\cmd\git.exe"
      )
    )
  )
  if not defined GITBIN if exist "%USERPROFILE%\.workbuddy\binaries\PortableGit\versions" (
    for /d %%V in ("%USERPROFILE%\.workbuddy\binaries\PortableGit\versions\*") do (
      if not defined GITBIN if exist "%%V\cmd\git.exe" set "GITBIN=%%V\cmd\git.exe"
    )
  )
)
if not defined GITBIN (
  echo [ERROR] Git not found.
  pause
  exit /b 1
)
echo [INFO] Using git: %GITBIN%

if not exist ".git" "%GITBIN%" init -b main
"%GITBIN%" config http.schannelCheckRevoke false
if defined HTTPS_PROXY "%GITBIN%" config http.sslVerify false
if defined HTTP_PROXY  "%GITBIN%" config http.sslVerify false
"%GITBIN%" config user.name >nul 2>nul || "%GITBIN%" config user.name "USB Everything Builder"
"%GITBIN%" config user.email >nul 2>nul || "%GITBIN%" config user.email "usb-everything@local"

"%GITBIN%" add -A
"%GITBIN%" diff --cached --quiet
if errorlevel 1 (
  "%GITBIN%" commit -m "USB Everything v1.0.0: portable U-disk search with system file icons"
)

"%GITBIN%" remote remove origin 2>nul
"%GITBIN%" remote add origin "https://github.com/%OWNER%/%REPO%.git"

rem Encode OWNER:TOKEN in memory only; never written to disk.
set "B64="
for /f "usebackq delims=" %%B in (`powershell.exe -NoProfile -Command "[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('%OWNER%:%TOKEN%'))"`) do set "B64=%%B"
set "TOKEN="

echo Pushing main with token...
"%GITBIN%" -c "http.extraHeader=Authorization: Basic %B64%" push -u origin main
set "B64="
if errorlevel 1 (
  echo.
  echo [ERROR] Push failed. Check that the token has "repo" scope and the
  echo         empty repository exists: https://github.com/new?name=%REPO%^&visibility=public
  pause
  exit /b 1
)

echo.
echo [OK] Pushed. GitHub Actions will compile USB-Everything.exe (with search
echo      icon) and publish Release v1.0.0 automatically.
echo      Actions: https://github.com/%OWNER%/%REPO%/actions
echo      Release: https://github.com/%OWNER%/%REPO%/releases/tag/v1.0.0
echo.
pause
exit /b 0
