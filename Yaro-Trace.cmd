@echo off
chcp 65001 >nul
setlocal EnableExtensions DisableDelayedExpansion
title Yaro — Профилирование задержек и фризов (WPR / WPA)

:: Проверка прав Администратора (нужны для wpr.exe)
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

set "YARO_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "YARO_PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"

where wpr.exe >nul 2>&1
if errorlevel 1 (
    echo.
    echo  [ОШИБКА] Встроенная утилита wpr.exe не найдена в системе.
    echo.
    pause
    exit /b 1
)

:menu
cls
echo.
echo ============================================================================
echo   YARO — ДИАГНОСТИКА ФРИЗОВ И ЗАДЕРЖЕК (Microsoft WPR / WPA)
echo ============================================================================
echo  Встроенный Windows Performance Recorder (wpr.exe) записывает точный
echo  ETW-трейс ядра: DPC/ISR драйверов, CPU, GPU, диск и звук.
echo  Само по себе ничего не меняет в системе и не висит в фоне.
echo.
echo   [1] Игры и микрофризы   — GeneralProfile + GPU  (CPU, GPU, DPC/ISR)
echo   [2] Звук и щелчки       — Audio + CPU           (аудиодрайвер, DPC)
echo   [3] Диск и подвисания   — GeneralProfile + DiskIO + FileIO
echo   [4] Установить / открыть Windows Performance Analyzer (WPA)
echo   [5] Отменить активную запись (wpr -cancel)
echo   [0] Выход
echo ============================================================================
echo.
set "CHOICE="
set /p "CHOICE=Выберите режим [0-5]: "
if defined CHOICE set "CHOICE=%CHOICE:"=%"
if "%CHOICE%"=="0" exit /b 0
if "%CHOICE%"=="1" goto :preset_gaming
if "%CHOICE%"=="2" goto :preset_audio
if "%CHOICE%"=="3" goto :preset_disk
if "%CHOICE%"=="4" goto :wpa_menu
if "%CHOICE%"=="5" goto :cancel_trace
goto :menu

:preset_gaming
set "TRACE_TAG=Gaming"
set "WPR_ARGS=-start GeneralProfile -start GPU -filemode"
goto :run_trace

:preset_audio
set "TRACE_TAG=Audio"
set "WPR_ARGS=-start Audio -start CPU -filemode"
goto :run_trace

:preset_disk
set "TRACE_TAG=Disk"
set "WPR_ARGS=-start GeneralProfile -start DiskIO -start FileIO -filemode"
goto :run_trace

:run_trace
:: Надёжное определение пути к Рабочему столу и временной метки без привязки к локали
set "OUT_DIR="
set "STAMP="
set "YARO_TRACE_CMD=$d=[Environment]::GetFolderPath('Desktop'); if(-not $d){$d=Join-Path $env:USERPROFILE 'Desktop'}; 'DIR|'+(Join-Path $d 'Yaro-Traces'); 'TS|'+(Get-Date -Format 'yyyyMMdd-HHmmss')"
for /f "usebackq tokens=1,* delims=|" %%A in (`"%YARO_PS%" -NoProfile -ExecutionPolicy Bypass -Command iex $env:YARO_TRACE_CMD`) do (
    if "%%A"=="DIR" set "OUT_DIR=%%B"
    if "%%A"=="TS"  set "STAMP=%%B"
)
if not defined OUT_DIR set "OUT_DIR=%USERPROFILE%\Desktop\Yaro-Traces"
if not defined STAMP set "STAMP=trace"
if not exist "%OUT_DIR%" mkdir "%OUT_DIR%" >nul 2>&1
set "ETL_FILE=%OUT_DIR%\Yaro-%TRACE_TAG%-%STAMP%.etl"

echo.
echo  [*] Запуск записи (%TRACE_TAG%)...
wpr.exe %WPR_ARGS%
if errorlevel 1 (
    echo.
    echo  [ОШИБКА] Не удалось запустить запись WPR.
    echo  Если предыдущая запись не была остановлена, выберите пункт [5] в меню.
    echo.
    pause
    goto :menu
)

echo.
echo  ==========================================================================
echo   ЗАПИСЬ ИДЁТ! Воспроизведите проблему / микрофриз (оптимально 15-30 сек).
echo   Слишком длинный трейс (больше 1-2 минут) займёт много места на диске.
echo  ==========================================================================
echo.
echo  Нажмите любую клавишу, чтобы ОСТАНОВИТЬ и сохранить трейс...
pause >nul

echo.
echo  [*] Остановка и сохранение трейса (может занять 10-30 секунд)...
wpr.exe -stop "%ETL_FILE%" "Yaro %TRACE_TAG% trace"
if errorlevel 1 (
    echo.
    echo  [ОШИБКА] Не удалось сохранить трейс. Очистка сессии...
    wpr.exe -cancel >nul 2>&1
    echo.
    pause
    goto :menu
)

echo.
echo  [+] Трейс сохранён:
echo      "%ETL_FILE%"
echo.
call :find_wpa
if not defined WPA_EXE goto :trace_no_wpa
set "OPEN_NOW="
set /p "OPEN_NOW=Открыть трейс в Windows Performance Analyzer (WPA) сейчас? (Y/N): "
if defined OPEN_NOW set "OPEN_NOW=%OPEN_NOW:"=%"
if /i "%OPEN_NOW%"=="Y" start "" "%WPA_EXE%" "%ETL_FILE%"
echo.
pause
goto :menu

:trace_no_wpa
echo  [i] Windows Performance Analyzer (WPA) не установлен.
echo      Выберите пункт [4] в меню, чтобы установить его с серверов Microsoft,
echo      либо откройте файл .etl вручную после установки WPA.
echo.
pause
goto :menu

:wpa_menu
echo.
call :find_wpa
if defined WPA_EXE (
    echo  [+] Найден WPA: "%WPA_EXE%"
    start "" "%WPA_EXE%"
    echo.
    pause
    goto :menu
)
echo  [*] Windows Performance Analyzer (WPA) не найден.
echo      Официальный бесплатный пакет Microsoft Store: 9N0W1B2BXGNZ
echo.
set "INST_WPA="
set /p "INST_WPA=Установить официальный Microsoft WPA через winget? (Y/N): "
if defined INST_WPA set "INST_WPA=%INST_WPA:"=%"
if /i not "%INST_WPA%"=="Y" goto :menu
where winget.exe >nul 2>&1
if errorlevel 1 (
    echo  [ОШИБКА] Утилита winget не найдена. Установите WPA из Microsoft Store
    echo           или скачайте Windows Performance Toolkit из Windows ADK.
    echo.
    pause
    goto :menu
)
echo.
winget.exe install --id 9N0W1B2BXGNZ --source msstore --accept-package-agreements --accept-source-agreements
echo.
pause
goto :menu

:cancel_trace
echo.
echo  [*] Отмена активной сессии WPR...
wpr.exe -cancel
echo.
pause
goto :menu

:find_wpa
set "WPA_EXE="
for /f "delims=" %%W in ('where wpa.exe 2^>nul') do (
    if not defined WPA_EXE set "WPA_EXE=%%W"
)
if not defined WPA_EXE if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\wpa.exe" set "WPA_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\wpa.exe"
if not defined WPA_EXE if exist "%ProgramFiles(x86)%\Windows Kits\10\Windows Performance Toolkit\wpa.exe" set "WPA_EXE=%ProgramFiles(x86)%\Windows Kits\10\Windows Performance Toolkit\wpa.exe"
if not defined WPA_EXE if exist "%ProgramFiles%\Windows Kits\10\Windows Performance Toolkit\wpa.exe" set "WPA_EXE=%ProgramFiles%\Windows Kits\10\Windows Performance Toolkit\wpa.exe"
exit /b 0
