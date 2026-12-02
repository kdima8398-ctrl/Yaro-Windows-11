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

set "TRACE_MODE=MEMORY"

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
if "%TRACE_MODE%"=="MEMORY" (
    echo  Режим буфера: [КОЛЬЦЕВОЙ В RAM] — не грузит диск, идеален для редких фризов
) else (
    echo  Режим буфера: [НА ДИСК -filemode] — с лимитом времени, меньше расход RAM
)
echo.
echo   [1] Игры и микрофризы   — GeneralProfile + GPU  (CPU, GPU, DPC/ISR)
echo   [2] Звук и щелчки       — Audio + CPU           (аудиодрайвер, DPC)
echo   [3] Диск и подвисания   — GeneralProfile + DiskIO + FileIO
echo   [4] Установить / открыть Windows Performance Analyzer (WPA)
echo   [5] Отменить активную запись (wpr -cancel)
echo   [6] Переключить режим буфера (RAM кольцевой / Диск -filemode)
echo   [0] Выход
echo ============================================================================
echo.
set "CHOICE="
set /p "CHOICE=Выберите режим [0-6]: "
if defined CHOICE set "CHOICE=%CHOICE:"=%"
if "%CHOICE%"=="0" exit /b 0
if "%CHOICE%"=="1" goto :preset_gaming
if "%CHOICE%"=="2" goto :preset_audio
if "%CHOICE%"=="3" goto :preset_disk
if "%CHOICE%"=="4" goto :wpa_menu
if "%CHOICE%"=="5" goto :cancel_trace
if "%CHOICE%"=="6" goto :toggle_mode
goto :menu

:toggle_mode
if "%TRACE_MODE%"=="MEMORY" (
    set "TRACE_MODE=FILE"
) else (
    set "TRACE_MODE=MEMORY"
)
goto :menu

:preset_gaming
set "TRACE_TAG=Gaming"
set "WPR_BASE=-start GeneralProfile -start GPU"
goto :run_trace

:preset_audio
set "TRACE_TAG=Audio"
set "WPR_BASE=-start Audio -start CPU"
goto :run_trace

:preset_disk
set "TRACE_TAG=Disk"
set "WPR_BASE=-start GeneralProfile -start DiskIO -start FileIO"
goto :run_trace

:run_trace
set "WPR_ARGS=%WPR_BASE%"
set "LIMIT_SEC=0"
if /i "%TRACE_MODE%"=="FILE" goto :ask_file_limit
goto :prepare_out

:ask_file_limit
set "WPR_ARGS=%WPR_BASE% -filemode"
echo.
echo  [i] Режим -filemode пишет события напрямую на диск во время замера.
echo      Для пресета DiskIO/FileIO и ловли редких фризов лучше кольцевой буфер в RAM.
set "LIMIT_IN="
set /p "LIMIT_IN=Лимит записи в секундах (Enter = 30 сек, 0 = остановить вручную): "
if defined LIMIT_IN set "LIMIT_IN=%LIMIT_IN:"=%"
if not defined LIMIT_IN set "LIMIT_IN=30"
set "LIMIT_BAD="
for /f "delims=0123456789" %%X in ("%LIMIT_IN%") do set "LIMIT_BAD=1"
if defined LIMIT_BAD (
    echo  [!] Введено не число — используется безопасный лимит 30 сек.
    set "LIMIT_SEC=30"
) else (
    set "LIMIT_SEC=%LIMIT_IN%"
)

:prepare_out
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
echo  [*] Запуск записи (%TRACE_TAG%, режим %TRACE_MODE%)...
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
if /i "%TRACE_MODE%"=="MEMORY" goto :wait_memory
if not "%LIMIT_SEC%"=="0" goto :wait_file_timed
echo  ==========================================================================
echo   ЗАПИСЬ НА ДИСК (-filemode) ИДЁТ БЕЗ ЛИМИТА!
echo   Остановите через 15-60 сек, чтобы трейс не раздул диск.
echo  ==========================================================================
echo.
echo  Нажмите любую клавишу, чтобы ОСТАНОВИТЬ и сохранить трейс...
pause >nul
goto :stop_trace

:wait_file_timed
echo  ==========================================================================
echo   ЗАПИСЬ НА ДИСК (-filemode) ИДЁТ (автостоп через %LIMIT_SEC% сек).
echo   Нажмите любую клавишу раньше, чтобы остановить и сохранить сразу.
echo  ==========================================================================
echo.
timeout /t %LIMIT_SEC%
goto :stop_trace

:wait_memory
echo  ==========================================================================
echo   ЗАПИСЬ В КОЛЬЦЕВОЙ БУФЕР RAM ИДЁТ! Диск не нагружается и не переполняется.
echo   Спокойно дождитесь микрофриза и СРАЗУ нажмите любую клавишу — сохранятся
echo   последние секунды до нажатия. (Буфер резервирует часть RAM на время записи.)
echo  ==========================================================================
echo.
echo  Нажмите любую клавишу, чтобы ОСТАНОВИТЬ и сохранить трейс...
pause >nul

:stop_trace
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
