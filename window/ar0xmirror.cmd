@echo off
setlocal
rem Launch the native PowerShell version without requiring Bash or WSL.
where pwsh >nul 2>nul
if errorlevel 1 goto windows_powershell
pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0ar0xmirror.ps1" %*
exit /b %errorlevel%

:windows_powershell
where powershell >nul 2>nul
if errorlevel 1 goto no_powershell
powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0ar0xmirror.ps1" %*
exit /b %errorlevel%

:no_powershell
echo ar0xmirror: PowerShell was not found. Install PowerShell 7 or use Windows PowerShell. 1>&2
exit /b 1
