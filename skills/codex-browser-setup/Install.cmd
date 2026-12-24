@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "PSModulePath="
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\setup.ps1" -OpenExtension -InitializeApi
set "RC=%ERRORLEVEL%"
echo Exit code: %RC%
if not "%RC%"=="0" pause
endlocal & exit /b %RC%
