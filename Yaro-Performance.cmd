@echo off
setlocal DisableDelayedExpansion
set "YARO_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "YARO_PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if "%~1"=="" goto :audit
"%YARO_PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\YaroPerformance.ps1" %*
goto :done
:audit
"%YARO_PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\YaroPerformance.ps1" -Mode Audit
:done
set "rc=%errorlevel%"
pause
exit /b %rc%
