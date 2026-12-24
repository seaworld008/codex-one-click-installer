@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "PSModulePath="
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\setup.ps1" -RestorePermissions
set "RC=%ERRORLEVEL%"
echo Exit code: %RC%
pause
endlocal & exit /b %RC%
