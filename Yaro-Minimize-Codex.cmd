@echo off
setlocal DisableDelayedExpansion
set "YARO_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "YARO_PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
"%YARO_PS%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0scripts\CodexWindow.ps1" -Action Minimize
if errorlevel 1 (
  pause
  exit /b 1
)
exit /b 0
