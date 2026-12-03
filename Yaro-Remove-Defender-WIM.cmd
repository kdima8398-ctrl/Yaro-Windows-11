@echo off
chcp 65001 >nul
setlocal EnableExtensions DisableDelayedExpansion
title Yaro — Отключение Windows Defender в образе install.wim (Windows 11 Pro)

:: Проверка прав Администратора
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo.
    echo ============================================================================
    echo  [ОШИБКА] Запустите этот скрипт от имени Администратора.
    echo  [ERROR]  Please right-click and 'Run as Administrator'.
    echo ============================================================================
    echo.
    pause
    exit /b 1
)

set "YARO_SELF=%~f0"
set "YARO_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "YARO_PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
set "YARO_PS_RUN=$c=((Get-Content -LiteralPath $env:YARO_SELF -Raw -Encoding UTF8) -split '(?m)^:: __YARO_PS_START__\r?$',2)[1]; & ([scriptblock]::Create($c)) -Mode $env:YARO_MODE"
set "SERVICES=WinDefend WdNisSvc Sense MDCoreSvc webthreatdefsvc webthreatdefusersvc wscsvc SecurityHealthService WdFilter WdBoot WdNisDrv"

echo.
echo ============================================================================
echo   YARO — ОФЛАЙН ОТКЛЮЧЕНИЕ DEFENDER В ОБРАЗЕ WINDOWS 11 PRO
echo ============================================================================
echo  Этот скрипт изменяет файл install.wim ДО установки системы.
echo  Меняется ТОЛЬКО редакция Windows 11 Pro: именно её ставит autounattend.xml.
echo  Отключаются ВСЕ службы (WinDefend, WdNisSvc, Sense, MDCoreSvc,
echo  webthreatdef*, wscsvc, SecurityHealthService), драйверы (WdFilter, WdBoot,
echo  WdNisDrv), политики и TamperProtection (со снятием защиты ACL SYSTEM).
echo  В конце скрипт проверяет, что действительно записалось, и пишет результат.
echo ============================================================================
echo.

:: 1. Поиск доступного для записи install.wim на флешках/дисках или запрос пути
set "WIM_PATH="
set "YARO_MODE=FindWim"
for /f "usebackq tokens=1,* delims=|" %%A in (`"%YARO_PS%" -NoProfile -ExecutionPolicy Bypass -Command iex $env:YARO_PS_RUN`) do (
    if "%%A"=="WIM" (
        set "WIM_PATH=%%B"
        echo  [+] Обнаружен доступный для записи образ: %%B
        goto :found_wim
    )
    if "%%A"=="SKIP_RO" (
        echo  [i] Пропущен образ только для чтения ^(смонтированный ISO^): %%B
    )
    if "%%A"=="ESD" (
        echo  [*] На диске %%B обнаружен сжатый install.esd ^(без install.wim^).
    )
)

:ask_path
echo.
echo Введите полный путь к файлу install.wim (или букву диска флешки, например E:):
set "USER_INPUT="
set /p "USER_INPUT=> "
if not defined USER_INPUT goto :ask_path
set "USER_INPUT=%USER_INPUT:"=%"
if "%USER_INPUT%"=="" goto :ask_path

set "YARO_INPUT=%USER_INPUT%"
set "YARO_MODE=ResolveInput"
for /f "usebackq tokens=1,* delims=|" %%A in (`"%YARO_PS%" -NoProfile -ExecutionPolicy Bypass -Command iex $env:YARO_PS_RUN`) do (
    if "%%A"=="WIM" (
        set "WIM_PATH=%%B"
        goto :found_wim
    )
    if "%%A"=="ESD" (
        echo.
        echo  [*] Обнаружен install.esd - сжатый образ: "%%B"
        echo      Файлы ESD нельзя изменять напрямую. Узнайте индекс Windows 11 Pro:
        echo      dism /Get-WimInfo /WimFile:"%%B"
        echo      Затем экспортируйте нужный индекс Pro из списка выше в install.wim:
        echo      dism /Export-Image /SourceImageFile:"%%B" /SourceIndex:ИНДЕКС_PRO /DestinationImageFile:"%%~dpBinstall.wim" /Compress:max
        echo.
        pause
        goto :ask_path
    )
    if "%%A"=="READONLY" (
        echo.
        echo  [ОШИБКА] Образ "%%B" находится на носителе только для чтения ^(ISO/DVD^)
        echo           или имеет атрибут Read-Only. Запишите образ на флешку через Rufus
        echo           или скопируйте install.wim на жёсткий диск.
        echo.
        goto :ask_path
    )
    if "%%A"=="ERR" (
        echo  [ОШИБКА] %%B
        goto :ask_path
    )
)
echo  [ОШИБКА] Не удалось распознать путь: "%USER_INPUT%"
goto :ask_path

:found_wim
echo.
echo  Выбран образ:
echo  "%WIM_PATH%"

:: 2. Автоматический выбор редакции: только Windows 11 Pro (EditionId = Professional, Build >= 22000).
echo.
echo  Поиск редакции Windows 11 Pro в образе...
set "INDEX="
set "WIM_ERR="
set "YARO_WIM=%WIM_PATH%"
set "YARO_MODE=GetProIndex"
for /f "usebackq tokens=1,* delims=|" %%A in (`"%YARO_PS%" -NoProfile -ExecutionPolicy Bypass -Command iex $env:YARO_PS_RUN`) do (
    if "%%A"=="IDX" set "INDEX=%%B"
    if "%%A"=="ERR" set "WIM_ERR=%%B"
)
if defined WIM_ERR (
    echo.
    echo [ОШИБКА] Не удалось прочитать образ: %WIM_ERR%
    echo          Проверьте целостность install.wim и права доступа.
    echo.
    pause
    exit /b 1
)
if not defined INDEX (
    echo.
    echo [ОШИБКА] В образе нет редакции Windows 11 Pro ^(EditionId = Professional^). Образ НЕ изменён.
    echo          Используйте официальный ISO Windows 11 с сайта Microsoft.
    echo.
    pause
    exit /b 1
)

echo.
echo  Внимание: перед продолжением убедитесь, что образ не открыт в других программах.
echo.
set "CONFIRM="
set /p "CONFIRM=Изменить редакцию Windows 11 Pro (индекс %INDEX%)? (Y/N): "
if defined CONFIRM set "CONFIRM=%CONFIRM:"=%"
if /i not "%CONFIRM%"=="Y" (
    echo Отменено пользователем.
    pause
    exit /b 0
)

set "CLEAN_APPS="
set /p "CLEAN_APPS=Удалить также 40+ встроенных UWP-приложений (Copilot, Teams, Xbox, Clipchamp) офлайн? (Y/N): "
if defined CLEAN_APPS set "CLEAN_APPS=%CLEAN_APPS:"=%"
set "REPACK_WIM="
set /p "REPACK_WIM=Перепаковать и сжать install.wim (оставить только Pro, без /ResetBase)? (Y/N): "
if defined REPACK_WIM set "REPACK_WIM=%REPACK_WIM:"=%"
set "RESET_BASE="
set /p "RESET_BASE=Очистить WinSxS (/StartComponentCleanup /ResetBase - необратимо фиксирует базу компонентов)? (Y/N): "
if defined RESET_BASE set "RESET_BASE=%RESET_BASE:"=%"

:: 3. Создание уникальной папки монтирования (никогда не трогает чужие каталоги)
set "WIM_MOUNTED=0"
set "SYS_LOADED=0"
set "SOFT_LOADED=0"
:make_mount_dir
set "MOUNT_DIR=%SystemDrive%\Yaro_Wim_Mount_%RANDOM%_%RANDOM%"
if exist "%MOUNT_DIR%" goto :make_mount_dir
mkdir "%MOUNT_DIR%"
if %errorlevel% neq 0 (
    echo [ОШИБКА] Не удалось создать временную папку монтирования "%MOUNT_DIR%".
    pause
    exit /b 1
)

:: 4. Монтирование WIM
echo.
echo [1/6] Монтирование образа Windows (это займет 1-3 минуты)...
dism /Mount-Wim /WimFile:"%WIM_PATH%" /Index:%INDEX% /MountDir:"%MOUNT_DIR%"
if %errorlevel% neq 0 (
    echo.
    echo [ОШИБКА] Не удалось смонтировать образ. Образ НЕ изменён.
    rd /s /q "%MOUNT_DIR%" >nul 2>&1
    pause
    exit /b 1
)
set "WIM_MOUNTED=1"

:: 4b. Опциональная офлайн-очистка UWP, Recall и WinSxS ДО загрузки кустов реестра (иначе DISM получит занятый куст)
set "REMOVED_APPS=0"
set "WINSXS_CLEANED=0"
if /i "%CLEAN_APPS%"=="Y" (
    echo.
    echo [2/6] Офлайн-удаление предустановленных UWP-приложений и Recall из образа...
    set "YARO_MOUNT=%MOUNT_DIR%"
    set "YARO_MODE=CleanOfflineApps"
    for /f "usebackq tokens=1,* delims=|" %%A in (`"%YARO_PS%" -NoProfile -ExecutionPolicy Bypass -Command iex $env:YARO_PS_RUN`) do (
        if "%%A"=="INFO" echo   %%B
        if "%%A"=="COUNT" set "REMOVED_APPS=%%B"
    )
) else (
    echo.
    echo [2/6] Офлайн-удаление UWP пропущено ^(выбрано N^).
)
if /i "%RESET_BASE%"=="Y" (
    echo.
    echo [*] Офлайн-очистка WinSxS ^(DISM /StartComponentCleanup /ResetBase^)...
    dism /Image:"%MOUNT_DIR%" /Cleanup-Image /StartComponentCleanup /ResetBase
    if errorlevel 1 (
        echo  [!] Очистка WinSxS не выполнена ^(возможно, в образе есть незавершённые обновления^) - продолжаем.
    ) else (
        set "WINSXS_CLEANED=1"
        echo  [+] Хранилище компонентов WinSxS в образе очищено.
    )
)

:: 5. Загрузка офлайн-кустов реестра
echo.
echo [3/6] Загрузка реестра смонтированного образа...
reg load HKLM\YARO_SYS "%MOUNT_DIR%\Windows\System32\config\SYSTEM" >nul
if %errorlevel% neq 0 (
    echo [ОШИБКА] Не удалось загрузить куст SYSTEM.
    goto :abort
)
set "SYS_LOADED=1"

reg load HKLM\YARO_SOFT "%MOUNT_DIR%\Windows\System32\config\SOFTWARE" >nul
if %errorlevel% neq 0 (
    echo [ОШИБКА] Не удалось загрузить куст SOFTWARE.
    goto :abort
)
set "SOFT_LOADED=1"

:: 6. Определение активного ControlSet, разблокировка ACL SYSTEM и отключение Defender
echo.
echo [4/6] Снятие защиты ACL с системных ключей и отключение Defender...
set "CONTROL_SET=ControlSet001"
set "YARO_CS_CMD=$v=[Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\YARO_SYS\Select','Current',1); if($v){ 'ControlSet{0:D3}' -f [int]$v }else{ 'ControlSet001' }"
for /f "usebackq delims=" %%C in (`"%YARO_PS%" -NoProfile -ExecutionPolicy Bypass -Command iex $env:YARO_CS_CMD`) do set "CONTROL_SET=%%C"
set "YARO_SERVICES=%SERVICES%"
set "YARO_CS=%CONTROL_SET%"
set "YARO_MODE=UnlockOffline"
"%YARO_PS%" -NoProfile -ExecutionPolicy Bypass -Command iex $env:YARO_PS_RUN
if %errorlevel% neq 0 (
    echo  [!] Предупреждение: часть прав ACL не удалось обновить автоматически.
)

set "FAILS=0"
set "ABSENT="
for %%S in (%SERVICES%) do (
    reg query "HKLM\YARO_SYS\%CONTROL_SET%\Services\%%S" >nul 2>&1
    if errorlevel 1 (
        call set "ABSENT=%%ABSENT%% %%S"
    ) else (
        reg add "HKLM\YARO_SYS\%CONTROL_SET%\Services\%%S" /v "Start" /t REG_DWORD /d 4 /f >nul 2>&1 || (
            echo    [x] Не записано: служба %%S, Start=4
            set /a FAILS+=1
        )
    )
)
reg query "HKLM\YARO_SYS\%CONTROL_SET%\Services\webthreatdefusersvc" >nul 2>&1 && call :setdw "HKLM\YARO_SYS\%CONTROL_SET%\Services\webthreatdefusersvc" UserServiceFlags 0

:: Политики отключения антивируса и защиты реального времени
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender" DisableAntiSpyware 1
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender" DisableAntiVirus 1
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender\Real-Time Protection" DisableRealtimeMonitoring 1
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender\Real-Time Protection" DisableBehaviorMonitoring 1
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender\Real-Time Protection" DisableOnAccessProtection 1
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender\Real-Time Protection" DisableScanOnRealtimeEnable 1
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender\Real-Time Protection" DisableIOAVProtection 1

:: Отключение телеметрии SpyNet
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender\Spynet" SpynetReporting 0
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender\Spynet" SubmitSamplesConsent 2

:: Отключение значка безопасности и уведомлений (включая защиту от 5-минутного окна wscui.cpl)
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender Security Center\Systray" HideSystray 1
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender Security Center\Notifications" DisableNotifications 1
call :setdw "HKLM\YARO_SOFT\Policies\Microsoft\Windows Defender Security Center\Notifications" DisableEnhancedNotifications 1
call :setdw "HKLM\YARO_SOFT\Microsoft\Windows\CurrentVersion\Policies\Explorer" HideSCAHealth 1
reg add "HKLM\YARO_SOFT\Microsoft\Windows\CurrentVersion\Security and Maintenance\Providers\COM\{E8433B72-5842-4d43-8645-BC2C35960837}" /v Disabled /t REG_DWORD /d 1 /f >nul 2>&1
for %%F in (cval FirstRunDisabled AntiVirusDisableNotify FirewallDisableNotify UacDisableNotify AutoUpdateDisableNotify InternetSettingsDisableNotify) do (
    reg add "HKLM\YARO_SOFT\Microsoft\Security Center" /v %%F /t REG_DWORD /d 1 /f >nul 2>&1
)
reg query "HKLM\YARO_SOFT\Microsoft\Windows Defender\UX Configuration" >nul 2>&1 && call :setdw "HKLM\YARO_SOFT\Microsoft\Windows Defender\UX Configuration" Notification_Suppress 1
reg delete "HKLM\YARO_SOFT\Microsoft\Windows\CurrentVersion\Run" /v "SecurityHealth" /f >nul 2>&1
reg query "HKLM\YARO_SYS\%CONTROL_SET%\Services\wscsvc" /v Start 2>nul | findstr /r /c:"0x4$" >nul && (
    if exist "%MOUNT_DIR%\Windows\System32\wscui.cpl" (
        takeown /F "%MOUNT_DIR%\Windows\System32\wscui.cpl" /A >nul 2>&1
        icacls "%MOUNT_DIR%\Windows\System32\wscui.cpl" /remove:d *S-1-1-0 /C >nul 2>&1
        icacls "%MOUNT_DIR%\Windows\System32\wscui.cpl" /grant "*S-1-5-32-544:(F)" /C >nul 2>&1
        icacls "%MOUNT_DIR%\Windows\System32\wscui.cpl" /deny "*S-1-1-0:(X)" /C >nul 2>&1
    )
)

:: Отключение Tamper Protection в настройках характеристик
call :setdw "HKLM\YARO_SOFT\Microsoft\Windows Defender\Features" TamperProtection 0

:: Проверка: что действительно записалось в реестр образа
echo.
echo  Проверка записанных значений...
set "OFF=0"
set "LEFT="
for %%S in (%SERVICES%) do (
    reg query "HKLM\YARO_SYS\%CONTROL_SET%\Services\%%S" >nul 2>&1
    if not errorlevel 1 (
        reg query "HKLM\YARO_SYS\%CONTROL_SET%\Services\%%S" /v Start 2>nul | findstr /r /c:"0x4$" >nul && (
            set /a OFF+=1
        ) || (
            call set "LEFT=%%LEFT%% %%S"
        )
    )
)
reg query "HKLM\YARO_SOFT\Microsoft\Windows Defender\Features" /v TamperProtection 2>nul | findstr /r /c:"0x0$" >nul || (
    call set "LEFT=%%LEFT%% TamperProtection"
)

:: 7. Выгрузка кустов. Если куст не выгружается, изменения нельзя сохранить безопасно.
echo.
echo [5/6] Сохранение и выгрузка веток реестра...
call :unload HKLM\YARO_SYS || (
    echo [ОШИБКА] Куст SYSTEM занят другой программой и не выгружается.
    goto :abort
)
set "SYS_LOADED=0"
call :unload HKLM\YARO_SOFT || (
    echo [ОШИБКА] Куст SOFTWARE занят другой программой и не выгружается.
    goto :abort
)
set "SOFT_LOADED=0"

:: 8. Сохранение изменений и размонтирование WIM
echo.
echo [6/6] Сохранение изменений в install.wim...
dism /Unmount-Wim /MountDir:"%MOUNT_DIR%" /Commit
if %errorlevel% neq 0 (
    echo.
    echo [ОШИБКА] Не удалось сохранить изменения в образ. Откат монтирования...
    dism /Unmount-Wim /MountDir:"%MOUNT_DIR%" /Discard >nul 2>&1
    if not errorlevel 1 rd /s /q "%MOUNT_DIR%" >nul 2>&1
    echo          Проверьте свободное место на диске и запустите скрипт снова.
    pause
    exit /b 1
)
set "WIM_MOUNTED=0"
rd /s /q "%MOUNT_DIR%" >nul 2>&1

if /i "%REPACK_WIM%"=="Y" (
    echo.
    echo [*] Перепаковка и сжатие редакции Windows 11 Pro ^(dism /Export-Image^)...
    set "YARO_WIM=%WIM_PATH%"
    set "YARO_INDEX=%INDEX%"
    set "YARO_MODE=RepackWim"
    for /f "usebackq tokens=1,* delims=|" %%A in (`"%YARO_PS%" -NoProfile -ExecutionPolicy Bypass -Command iex $env:YARO_PS_RUN`) do (
        if "%%A"=="OK" (
            set "INDEX=1"
            echo  [+] %%B
        )
        if "%%A"=="WARN" echo  [!] %%B
    )
)

:: 9. Честный итог
echo.
echo ============================================================================
if not defined LEFT if "%FAILS%"=="0" (
    echo   ГОТОВО! Windows 11 Pro, индекс %INDEX%: отключено служб и драйверов: %OFF%.
    if /i "%CLEAN_APPS%"=="Y" echo   Офлайн удалено предустановленных UWP-пакетов: %REMOVED_APPS%.
    if "%WINSXS_CLEANED%"=="1" echo   Очищено хранилище компонентов WinSxS ^(/StartComponentCleanup /ResetBase^).
    echo   TamperProtection = 0 и все политики Defender записаны без ошибок.
    echo   Образ можно использовать для чистой установки.
    if defined ABSENT echo   В этой сборке Windows нет служб:%ABSENT%
    echo ============================================================================
    echo.
    pause
    exit /b 0
)
echo   ГОТОВО С ПРЕДУПРЕЖДЕНИЯМИ. Windows 11 Pro, индекс %INDEX%.
echo   Отключено служб и драйверов: %OFF%.
if defined LEFT echo   НЕ отключены:%LEFT%
if not "%FAILS%"=="0" echo   Не записано параметров: %FAILS% - см. строки [x] выше.
if defined ABSENT echo   В этой сборке Windows нет служб:%ABSENT%
echo ============================================================================
echo.
pause
exit /b 2

:: ---------------------------------------------------------------------------
:: Подпрограммы
:: ---------------------------------------------------------------------------
:setdw
reg add "%~1" /v "%~2" /t REG_DWORD /d %~3 /f >nul 2>&1 && exit /b 0
echo    [x] Не записано: %~1\%~2 = %~3
set /a FAILS+=1
exit /b 1

:unload
for /l %%N in (1,1,5) do (
    reg unload %1 >nul 2>&1 && exit /b 0
    ping -n 3 127.0.0.1 >nul
)
exit /b 1

:abort
echo.
echo  [*] Изменения НЕ сохранены. Освобождение ресурсов текущего запуска...
if "%SYS_LOADED%"=="1" reg unload HKLM\YARO_SYS >nul 2>&1
if "%SOFT_LOADED%"=="1" reg unload HKLM\YARO_SOFT >nul 2>&1
if "%WIM_MOUNTED%"=="1" (
    dism /Unmount-Wim /MountDir:"%MOUNT_DIR%" /Discard >nul 2>&1
    if errorlevel 1 (
        echo  [!] Не удалось размонтировать "%MOUNT_DIR%" - каталог сохранён для ручной проверки.
    ) else (
        rd /s /q "%MOUNT_DIR%" >nul 2>&1
    )
)
echo.
pause
exit /b 1

:: __YARO_PS_START__
param(
  [Parameter(Mandatory)]
  [ValidateSet('FindWim', 'ResolveInput', 'GetProIndex', 'CleanOfflineApps', 'UnlockOffline', 'RepackWim')]
  [string]$Mode
)

$ErrorActionPreference = 'Stop'

function Test-WritableWimPath([string]$FilePath) {
  if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { return 'MISSING' }
  $root = [IO.Path]::GetPathRoot($FilePath)
  if ($root) {
    $drive = [IO.DriveInfo]::new($root)
    if ($drive.DriveType -eq 'CDRom') { return 'READONLY' }
  }
  $item = Get-Item -LiteralPath $FilePath -Force
  if ($item.IsReadOnly) { return 'READONLY' }
  return 'OK'
}

switch ($Mode) {
  'FindWim' {
    $esdDrives = @()
    foreach ($letter in (68..90 | ForEach-Object { [char]$_ })) {
      $root = "${letter}:\"
      $drive = [IO.DriveInfo]::new($root)
      if (-not $drive.IsReady) { continue }
      $wim = Join-Path $root 'sources\install.wim'
      $esd = Join-Path $root 'sources\install.esd'
      if (Test-Path -LiteralPath $wim -PathType Leaf) {
        if ($drive.DriveType -eq 'CDRom' -or (Get-Item -LiteralPath $wim -Force).IsReadOnly) {
          "SKIP_RO|$wim"
          continue
        }
        "WIM|$wim"
        return
      }
      if ($drive.DriveType -ne 'CDRom' -and (Test-Path -LiteralPath $esd -PathType Leaf)) {
        $esdDrives += "${letter}:"
      }
    }
    foreach ($d in $esdDrives) { "ESD|$d" }
    return
  }

  'ResolveInput' {
    $raw = [string]$env:YARO_INPUT
    $raw = $raw.Trim().Trim('"')
    if (-not $raw) { "ERR|Пустой путь."; return }

    if ($raw -match '^[A-Za-z]:?$') {
      $raw = $raw.Substring(0, 1).ToUpper() + ':\'
    }

    if (Test-Path -LiteralPath $raw -PathType Container) {
      $candidates = @(
        (Join-Path $raw 'sources\install.wim'),
        (Join-Path $raw 'install.wim')
      )
      foreach ($c in $candidates) {
        $st = Test-WritableWimPath $c
        if ($st -eq 'OK') { "WIM|$c"; return }
        if ($st -eq 'READONLY') { "READONLY|$c"; return }
      }
      foreach ($e in (Join-Path $raw 'sources\install.esd'), (Join-Path $raw 'install.esd')) {
        if (Test-Path -LiteralPath $e -PathType Leaf) { "ESD|$e"; return }
      }
      foreach ($s in (Join-Path $raw 'sources\install.swm'), (Join-Path $raw 'install.swm')) {
        if (Test-Path -LiteralPath $s -PathType Leaf) { "ERR|Разделённые образы .swm не поддерживаются; объедините их в install.wim."; return }
      }
      "ERR|В папке `"$raw`" не найден файл install.wim."
      return
    }

    if (Test-Path -LiteralPath $raw -PathType Leaf) {
      if ($raw -like '*.esd') { "ESD|$raw"; return }
      if ($raw -like '*.swm') { "ERR|Разделённые образы .swm не поддерживаются; объедините их в install.wim."; return }
      $st = Test-WritableWimPath $raw
      if ($st -eq 'READONLY') { "READONLY|$raw"; return }
      "WIM|$raw"
      return
    }

    "ERR|Файл или папка не найдены: `"$raw`""
    return
  }

  'GetProIndex' {
    $p = $env:YARO_WIM
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return }
    try {
      $imgs = @(Get-WindowsImage -ImagePath $p -ErrorAction Stop)
      foreach ($i in $imgs) {
        $d = Get-WindowsImage -ImagePath $p -Index $i.ImageIndex -ErrorAction Stop
        $ver = $null
        try { $ver = [version]$d.Version } catch { }
        $isClient = [string]::IsNullOrEmpty($d.InstallationType) -or ($d.InstallationType -eq 'Client')
        $isWin11 = ($null -ne $ver -and $ver.Major -ge 10 -and $ver.Build -ge 22000)
        if ($d.EditionId -eq 'Professional' -and $isClient -and $isWin11) {
          [Console]::Error.WriteLine("  [+] $($d.ImageName) - index $($d.ImageIndex), version $($d.Version)")
          "IDX|$($d.ImageIndex)"
          break
        }
      }
    } catch {
      "ERR|$($_.Exception.Message)"
    }
    return
  }

  'CleanOfflineApps' {
    $mount = $env:YARO_MOUNT
    if (-not $mount -or -not (Test-Path -LiteralPath $mount -PathType Container)) { "COUNT|0"; return }
    $commonPath = Join-Path (Split-Path -Parent $env:YARO_SELF) 'scripts\YaroCommon.ps1'
    $apps = if (Test-Path -LiteralPath $commonPath -PathType Leaf) {
      . $commonPath
      Get-YaroRemoveApps
    } else {
      @(
        'Microsoft.GamingApp', 'Microsoft.GamingServices', 'Microsoft.XboxApp', 'Microsoft.Xbox.TCUI',
        'Microsoft.XboxIdentityProvider', 'Microsoft.XboxGamingOverlay', 'Microsoft.XboxGameOverlay', 'Microsoft.XboxSpeechToTextOverlay',
        'Microsoft.BingSearch', 'Microsoft.Copilot', 'Microsoft.Windows.Ai.Copilot.Provider',
        'Microsoft.WidgetsPlatformRuntime', 'MicrosoftWindows.Client.WebExperience',
        'Microsoft.WindowsMaps', 'Microsoft.MicrosoftStickyNotes', 'MicrosoftCorporationII.MicrosoftFamily',
        'Microsoft.ZuneVideo', 'Microsoft.WindowsCamera', 'Microsoft.ApplicationCompatibilityEnhancements',
        'Microsoft.WindowsAlarms', 'Microsoft.Getstarted', 'Microsoft.YourPhone', 'MSTeams', 'MicrosoftTeams',
        'Clipchamp.Clipchamp', 'Microsoft.PowerAutomateDesktop', 'Microsoft.Windows.DevHome',
        'Microsoft.WindowsFeedbackHub', 'Microsoft.MicrosoftSolitaireCollection', 'Microsoft.BingNews',
        'Microsoft.BingWeather', 'MicrosoftWindows.CrossDevice', 'Microsoft.Edge.GameAssist',
        'AppUp.IntelGraphicsControlPanel', 'Microsoft.549981C3F5F10', 'Microsoft.MicrosoftOfficeHub',
        'Microsoft.OutlookForWindows', 'Microsoft.Todos', 'Microsoft.People', 'Microsoft.GetHelp',
        'Microsoft.WindowsSoundRecorder', 'MicrosoftCorporationII.QuickAssist'
      )
    }
    $removed = 0
    try {
      $prov = @(Get-AppxProvisionedPackage -Path $mount -ErrorAction Stop | Where-Object { $_.DisplayName -in $apps })
      foreach ($pkg in $prov) {
        try {
          Remove-AppxProvisionedPackage -Path $mount -PackageName $pkg.PackageName -ErrorAction Stop | Out-Null
          $removed++
          "INFO|[-] $($pkg.DisplayName)"
        } catch {
          "INFO|[!] Не удалось удалить $($pkg.DisplayName): $($_.Exception.Message)"
        }
      }
      $recall = Get-WindowsOptionalFeature -Path $mount -FeatureName 'Recall' -ErrorAction SilentlyContinue
      if ($recall -and $recall.State -eq 'Enabled') {
        Disable-WindowsOptionalFeature -Path $mount -FeatureName 'Recall' -ErrorAction SilentlyContinue | Out-Null
        "INFO|[-] Отключён компонент Recall"
      }
    } catch {
      "INFO|[!] Ошибка чтения UWP-пакетов: $($_.Exception.Message)"
    }
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    "COUNT|$removed"
    return
  }

  'UnlockOffline' {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class YaroWimPriv {
  [DllImport("advapi32.dll", SetLastError = true)]
  static extern bool OpenProcessToken(IntPtr ProcessHandle, uint DesiredAccess, out IntPtr TokenHandle);
  [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
  static extern bool LookupPrivilegeValue(string lpSystemName, string lpName, out LUID lpLuid);
  [DllImport("advapi32.dll", SetLastError = true)]
  static extern bool AdjustTokenPrivileges(IntPtr TokenHandle, bool DisableAllPrivileges, ref TOKEN_PRIVILEGES NewState, int BufferLength, IntPtr PreviousState, IntPtr ReturnLength);
  [DllImport("kernel32.dll", SetLastError = true)]
  static extern bool CloseHandle(IntPtr hObject);

  [StructLayout(LayoutKind.Sequential)] struct LUID { public uint LowPart; public int HighPart; }
  [StructLayout(LayoutKind.Sequential)] struct LUID_AND_ATTRIBUTES { public LUID Luid; public uint Attributes; }
  [StructLayout(LayoutKind.Sequential)] struct TOKEN_PRIVILEGES { public uint PrivilegeCount; public LUID_AND_ATTRIBUTES Privileges; }

  public static bool Enable(string name) {
    IntPtr hTok = IntPtr.Zero;
    try {
      if (!OpenProcessToken(System.Diagnostics.Process.GetCurrentProcess().Handle, 0x0028, out hTok)) return false;
      LUID luid;
      if (!LookupPrivilegeValue(null, name, out luid)) return false;
      TOKEN_PRIVILEGES tp = new TOKEN_PRIVILEGES { PrivilegeCount = 1, Privileges = new LUID_AND_ATTRIBUTES { Luid = luid, Attributes = 2 } };
      if (!AdjustTokenPrivileges(hTok, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero)) return false;
      return Marshal.GetLastWin32Error() == 0;
    } finally {
      if (hTok != IntPtr.Zero) CloseHandle(hTok);
    }
  }
}
'@ -ErrorAction Stop

    if (-not [YaroWimPriv]::Enable('SeTakeOwnershipPrivilege')) {
      throw 'Не удалось активировать привилегию SeTakeOwnershipPrivilege.'
    }
    [void][YaroWimPriv]::Enable('SeRestorePrivilege')

    $adminSid = [System.Security.Principal.SecurityIdentifier]'S-1-5-32-544'
    $inherit = [System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit
    $prop = [System.Security.AccessControl.PropagationFlags]::None
    $allow = [System.Security.AccessControl.AccessControlType]::Allow
    $full = [System.Security.AccessControl.RegistryRights]::FullControl
    $fullRule = New-Object System.Security.AccessControl.RegistryAccessRule($adminSid, $full, $inherit, $prop, $allow)

    function Unlock-YaroKey([string]$SubPath) {
      $needsGrant = $true
      $probe = $null
      try {
        $probe = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($SubPath, $false)
        if ($null -eq $probe) { return }
        $sd = $probe.GetAccessControl([System.Security.AccessControl.AccessControlSections]::Access)
        $hasAllow = $false
        $hasDeny = $false
        foreach ($r in $sd.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])) {
          if ($r.IdentityReference -ne $adminSid) { continue }
          if ($r.AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Deny) {
            $hasDeny = $true
          } elseif ($r.AccessControlType -eq $allow -and (($r.RegistryRights -band $full) -eq $full)) {
            $hasAllow = $true
          }
        }
        if ($hasAllow -and -not $hasDeny) { $needsGrant = $false }
      } catch [System.Security.SecurityException] {
        $needsGrant = $true
      } finally {
        if ($probe) { $probe.Close() }
      }
      if (-not $needsGrant) { return }

      $kOwn = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey(
        $SubPath,
        [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree,
        [System.Security.AccessControl.RegistryRights]::TakeOwnership
      )
      if ($null -eq $kOwn) { return }
      try {
        $ownAcl = $kOwn.GetAccessControl([System.Security.AccessControl.AccessControlSections]::Owner)
        $ownAcl.SetOwner($adminSid)
        $kOwn.SetAccessControl($ownAcl)
      } finally {
        $kOwn.Close()
      }

      $kPerm = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey(
        $SubPath,
        [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree,
        ([System.Security.AccessControl.RegistryRights]::ReadPermissions -bor [System.Security.AccessControl.RegistryRights]::ChangePermissions)
      )
      if ($null -eq $kPerm) { return }
      try {
        $permAcl = $kPerm.GetAccessControl([System.Security.AccessControl.AccessControlSections]::Access)
        $permAcl.SetAccessRule($fullRule)
        $kPerm.SetAccessControl($permAcl)
        "  [i] Выданы права Администратора: HKLM\$SubPath"
      } finally {
        $kPerm.Close()
      }
    }

    $cs = if ($env:YARO_CS) { $env:YARO_CS } else { 'ControlSet001' }
    $svcs = @($env:YARO_SERVICES -split '\s+' | Where-Object { $_ })
    foreach ($s in $svcs) {
      Unlock-YaroKey "YARO_SYS\$cs\Services\$s"
    }
    foreach ($softPath in @(
      'YARO_SOFT\Microsoft\Windows Defender',
      'YARO_SOFT\Microsoft\Windows Defender\Features',
      'YARO_SOFT\Microsoft\Windows Defender\UX Configuration',
      'YARO_SOFT\Policies\Microsoft\Windows Defender',
      'YARO_SOFT\Policies\Microsoft\Windows Defender\Real-Time Protection',
      'YARO_SOFT\Policies\Microsoft\Windows Defender\Spynet',
      'YARO_SOFT\Policies\Microsoft\Windows Defender Security Center',
      'YARO_SOFT\Microsoft\Security Center',
      'YARO_SOFT\Microsoft\Windows\CurrentVersion\Security and Maintenance\Providers\COM\{E8433B72-5842-4d43-8645-BC2C35960837}'
    )) {
      Unlock-YaroKey $softPath
    }

    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    return
  }

  'RepackWim' {
    $wim = $env:YARO_WIM
    $idx = $env:YARO_INDEX
    if (-not $wim -or -not (Test-Path -LiteralPath $wim -PathType Leaf)) {
      "WARN|Образ не найден для перепаковки."
      return
    }
    $sysRoot = [IO.Path]::GetPathRoot($env:SystemDrive + '\')
    $sysDrive = [IO.DriveInfo]::new($sysRoot)
    if ($sysDrive.AvailableFreeSpace -lt 7GB) {
      "WARN|Недостаточно свободного места на $env:SystemDrive (нужно >= 7 ГБ); сохранён исходный изменённый install.wim."
      return
    }
    $oldBytes = (Get-Item -LiteralPath $wim).Length
    $runId = [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $tmpExport = Join-Path $sysRoot "Yaro_Export_$runId.wim"
    try {
      & dism.exe /Export-Image "/SourceImageFile:$wim" "/SourceIndex:$idx" "/DestinationImageFile:$tmpExport" /Compress:max /CheckIntegrity *> $null
      if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tmpExport -PathType Leaf)) {
        "WARN|Ошибка экспорта DISM (код $LASTEXITCODE); сохранён исходный изменённый install.wim."
        return
      }
      $newBytes = (Get-Item -LiteralPath $tmpExport).Length
      if ($newBytes -lt 1GB) {
        "WARN|Экспортированный образ слишком мал ($([math]::Round($newBytes/1MB)) МБ); исходный install.wim не тронут."
        return
      }
      $dstRoot = [IO.Path]::GetPathRoot($wim)
      $dstDrive = [IO.DriveInfo]::new($dstRoot)
      if ($dstDrive.DriveFormat -eq 'FAT32' -and $newBytes -ge 4294967295) {
        "WARN|Носитель FAT32 не принимает файл >= 4 ГБ ($([math]::Round($newBytes/1MB)) МБ); исходный install.wim не тронут."
        return
      }
      $staged = "$wim.yaro_tmp_$runId"
      if ($dstDrive.AvailableFreeSpace -ge ($newBytes + 128MB)) {
        [IO.File]::Copy($tmpExport, $staged, $false)
        if ((Get-Item -LiteralPath $staged).Length -ne $newBytes) {
          Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
          "WARN|Размер копии не совпал; исходный install.wim не тронут."
          return
        }
        & dism.exe /Get-WimInfo "/WimFile:$staged" /Index:1 *> $null
        if ($LASTEXITCODE -ne 0) {
          Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
          "WARN|Копия на целевом диске не прошла проверку DISM (код $LASTEXITCODE); исходный install.wim не тронут."
          return
        }
        $backup = "$wim.yaro_bak_$runId"
        [IO.File]::Move($wim, $backup)
        try {
          [IO.File]::Move($staged, $wim)
          Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue
        } catch {
          if (-not (Test-Path -LiteralPath $wim) -and (Test-Path -LiteralPath $backup)) {
            [IO.File]::Move($backup, $wim)
          }
          throw
        }
      } else {
        "WARN|На носителе $dstRoot нет места для безопасной атомарной замены (+$([math]::Round(($newBytes+128MB)/1MB)) МБ); сохранён исходный изменённый install.wim."
        return
      }
      $oldMb = [math]::Round($oldBytes / 1MB)
      $newMb = [math]::Round($newBytes / 1MB)
      "OK|Образ безопасно перепакован (только Windows 11 Pro, индекс 1): ${oldMb} МБ -> ${newMb} МБ."
    } catch {
      "WARN|Ошибка перепаковки: $($_.Exception.Message); исходный install.wim сохранён."
    } finally {
      if (Test-Path -LiteralPath $tmpExport) { Remove-Item -LiteralPath $tmpExport -Force -ErrorAction SilentlyContinue }
    }
    return
  }
}
