@echo off
setlocal DisableDelayedExpansion
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%~dp0scripts\CodexWindow.ps1" -Action Minimize
if errorlevel 1 (
  pause
  exit /b 1
)
exit /b 0
