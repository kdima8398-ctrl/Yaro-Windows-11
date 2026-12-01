@echo off
chcp 65001 >nul
setlocal EnableExtensions DisableDelayedExpansion
title Yaro — Отключение Windows Defender на установленной системе

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo.
    echo ============================================================================
    echo  [ОШИБКА] Запустите этот скрипт от имени Администратора.
    echo ============================================================================
    echo.
    pause
    exit /b 1
)

set "YARO_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "YARO_PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"

"%YARO_PS%" -NoProfile -ExecutionPolicy Bypass -Command "$cv=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -EA Stop; $b=[int]$cv.CurrentBuild; if($cv.EditionID -ne 'Professional' -or $cv.InstallationType -ne 'Client' -or $b -lt 22000){ exit 1 }"
if errorlevel 1 (
    echo.
    echo  [ОШИБКА] Скрипт предназначен только для Windows 11 Pro ^(EditionID=Professional, build ^>= 22000^).
    echo.
    pause
    exit /b 1
)

echo.
echo ============================================================================
echo   ОТКЛЮЧЕНИЕ WINDOWS DEFENDER НА ЖИВОЙ WINDOWS 11
echo ============================================================================
echo.
echo  ВАЖНО: В Windows 11 включена системная "Защита от подделки" (Tamper Protection).
echo  Пока она включена, операционная система блокирует попытки скриптов
echo  изменить настройки и службы Defender (ошибка "Access is denied").
echo.
echo  ШАГ 1: Сейчас откроется окно настроек Безопасности Windows.
echo  Вам нужно вручную перевести в положение "ВЫКЛ" два тумблера:
echo    1) Защита в режиме реального времени
echo    2) Защита от подделки (Tamper Protection)
echo.
pause

start windowsdefender:

echo.
echo  После того, как вы выключили оба тумблера в открывшемся окне,
echo  нажмите любую клавишу для отключения служб и политик...
pause >nul

echo.
echo  [1/5] Применение политик отключения антивируса...
set "FAILS=0"
call :setdw "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender" DisableAntiSpyware 1
call :setdw "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender" DisableAntiVirus 1
call :setdw "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" DisableRealtimeMonitoring 1
call :setdw "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" DisableBehaviorMonitoring 1
call :setdw "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" DisableOnAccessProtection 1
call :setdw "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" DisableScanOnRealtimeEnable 1
call :setdw "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" DisableIOAVProtection 1
call :setdw "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Systray" HideSystray 1
call :setdw "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Notifications" DisableNotifications 1
call :setdw "HKLM\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Notifications" DisableEnhancedNotifications 1
call :setdw "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" HideSCAHealth 1
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v HideSCAHealth /t REG_DWORD /d 1 /f >nul 2>&1
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.SecurityAndMaintenance" /v Enabled /t REG_DWORD /d 0 /f >nul 2>&1

echo  [2/5] Снятие защиты ACL со служб Defender (wscsvc, SecurityHealthService)...
set "SERVICES=WinDefend WdNisSvc Sense MDCoreSvc webthreatdefsvc webthreatdefusersvc wscsvc SecurityHealthService WdFilter WdBoot WdNisDrv"
set "YARO_SERVICES=%SERVICES%"
"%YARO_PS%" -NoProfile -ExecutionPolicy Bypass -Command "Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class P{[DllImport(\"advapi32.dll\")]public static extern bool OpenProcessToken(IntPtr h,uint a,out IntPtr t);[DllImport(\"advapi32.dll\",CharSet=CharSet.Unicode)]public static extern bool LookupPrivilegeValue(string s,string n,out L l);[DllImport(\"advapi32.dll\")]public static extern bool AdjustTokenPrivileges(IntPtr t,bool d,ref T tp,uint l,IntPtr p,IntPtr r);public struct L{public uint a;public int b;}public struct T{public uint c;public L l;public uint a;}public static void E(string n){IntPtr h;if(OpenProcessToken(System.Diagnostics.Process.GetCurrentProcess().Handle,0x28,out h)){T t=new T{c=1,a=2};if(LookupPrivilegeValue(null,n,out t.l))AdjustTokenPrivileges(h,false,ref t,0,IntPtr.Zero,IntPtr.Zero);}}}'; [P]::E('SeTakeOwnershipPrivilege'); [P]::E('SeRestorePrivilege'); $sid=[System.Security.Principal.SecurityIdentifier]'S-1-5-32-544'; $rule=New-Object System.Security.AccessControl.RegistryAccessRule($sid,[System.Security.AccessControl.RegistryRights]::FullControl,([System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit),[System.Security.AccessControl.PropagationFlags]::None,[System.Security.AccessControl.AccessControlType]::Allow); $keys=@($env:YARO_SERVICES -split '\s+'|?{$_}|%{\"SYSTEM\CurrentControlSet\Services\$_\"}) + @('SOFTWARE\Microsoft\Security Center','SOFTWARE\Microsoft\Windows\CurrentVersion\Security and Maintenance\Providers\COM\{E8433B72-5842-4d43-8645-BC2C35960837}'); foreach($sub in $keys){try{$k1=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sub,'ReadWriteSubTree','TakeOwnership'); if($k1){$o=$k1.GetAccessControl('Owner');$o.SetOwner($sid);$k1.SetAccessControl($o);$k1.Close()}; $k2=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sub,'ReadWriteSubTree','ReadPermissions,ChangePermissions'); if($k2){$p=$k2.GetAccessControl('Access');$p.SetAccessRule($rule);$k2.SetAccessControl($p);$k2.Close()}}catch{}}" >nul 2>&1

echo  [3/5] Отключение системных служб и драйверов (включая MDCoreSvc и webthreatdef)...
for %%S in (%SERVICES%) do (
    reg query "HKLM\SYSTEM\CurrentControlSet\Services\%%S" >nul 2>&1 && (
        reg add "HKLM\SYSTEM\CurrentControlSet\Services\%%S" /v "Start" /t REG_DWORD /d 4 /f >nul 2>&1
        sc config %%S start= disabled >nul 2>&1
        sc stop %%S >nul 2>&1
    )
)
reg query "HKLM\SYSTEM\CurrentControlSet\Services\wscsvc" /v Start 2>nul | findstr /r /c:"0x4$" >nul && (
    reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Security and Maintenance\Providers\COM\{E8433B72-5842-4d43-8645-BC2C35960837}" /v Disabled /t REG_DWORD /d 1 /f >nul 2>&1
    for %%F in (cval FirstRunDisabled AntiVirusDisableNotify FirewallDisableNotify UacDisableNotify AutoUpdateDisableNotify InternetSettingsDisableNotify) do (
        reg add "HKLM\SOFTWARE\Microsoft\Security Center" /v %%F /t REG_DWORD /d 1 /f >nul 2>&1
    )
    if exist "%SystemRoot%\System32\wscui.cpl" (
        takeown /F "%SystemRoot%\System32\wscui.cpl" /A >nul 2>&1
        icacls "%SystemRoot%\System32\wscui.cpl" /remove:d *S-1-1-0 /C >nul 2>&1
        icacls "%SystemRoot%\System32\wscui.cpl" /grant "*S-1-5-32-544:(F)" /C >nul 2>&1
        icacls "%SystemRoot%\System32\wscui.cpl" /deny "*S-1-1-0:(X)" /C >nul 2>&1
    )
)
reg query "HKLM\SYSTEM\CurrentControlSet\Services\webthreatdefusersvc" >nul 2>&1 && reg add "HKLM\SYSTEM\CurrentControlSet\Services\webthreatdefusersvc" /v "UserServiceFlags" /t REG_DWORD /d 0 /f >nul 2>&1
"%YARO_PS%" -NoProfile -Command "Get-Service 'webthreatdefusersvc*' -ErrorAction SilentlyContinue | Stop-Service -Force -ErrorAction SilentlyContinue" >nul 2>&1

echo  [4/5] Удаление значка из автозагрузки и отключение задач Defender...
reg delete "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" /v "SecurityHealth" /f >nul 2>&1
for %%T in ("Cache Maintenance" "Cleanup" "Scheduled Scan" "Verification") do (
    schtasks /Change /TN "\Microsoft\Windows\Windows Defender\Windows Defender %%~T" /DISABLE >nul 2>&1
)

echo  [5/5] Проверка результата...
set "OFF=0"
set "LEFT="
for %%S in (%SERVICES%) do (
    reg query "HKLM\SYSTEM\CurrentControlSet\Services\%%S" >nul 2>&1
    if not errorlevel 1 (
        reg query "HKLM\SYSTEM\CurrentControlSet\Services\%%S" /v Start 2>nul | findstr /r /c:"0x4$" >nul && (
            set /a OFF+=1
        ) || (
            call set "LEFT=%%LEFT%% %%S"
        )
    )
)

echo.
echo ============================================================================
if not defined LEFT if "%FAILS%"=="0" (
    echo   ГОТОВО. Отключено служб и драйверов Defender: %OFF%. Все политики записаны.
    echo   Перезагрузите компьютер для окончательного применения изменений.
    echo ============================================================================
    echo.
    pause
    exit /b 0
)
echo   ГОТОВО ЧАСТИЧНО. Отключено служб и драйверов: %OFF%.
if defined LEFT echo   Windows НЕ дала отключить:%LEFT%
if not "%FAILS%"=="0" echo   Не записано политик: %FAILS% - см. строки [x] выше.
echo   Возможная причина - активная "Защита от подделки" (Tamper Protection) или системная блокировка ACL.
echo   Проверьте Безопасность Windows, перезагрузитесь и запустите скрипт снова
echo   (либо используйте офлайн-вариант Yaro-Remove-Defender-WIM.cmd).
echo ============================================================================
echo.
pause
exit /b 2

:setdw
reg add "%~1" /v "%~2" /t REG_DWORD /d %~3 /f >nul 2>&1 && exit /b 0
echo    [x] Не записано: %~1\%~2 = %~3
set /a FAILS+=1
exit /b 1
