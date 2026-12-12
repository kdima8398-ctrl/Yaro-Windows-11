<p align="center"><img src="assets/yaro-banner.png" alt="Yaro — Windows 11, distilled" width="100%"></p>

# Yaro — облегчённая Windows 11 из официального образа

[English](README.md) | **Русский**

Yaro превращает чистую установку **официальной** Windows 11 в лёгкую, тихую и быструю систему:
без рекламы и предустановленного мусора, с минимумом телеметрии и фоновых служб, с настройками
для максимальной производительности в играх и комфортной разработки (Python, WSL2, Docker).

В репозитории **нет пиратских файлов Windows**. Образ скачивается напрямую с официального сайта Microsoft, а Yaro — это файл автоматических ответов (`autounattend.xml`) и продуманные скрипты, которые настраивают систему во время и после установки.

> [!WARNING]
> По умолчанию Yaro **отключает Microsoft Defender, SmartScreen, окна подтверждения UAC, автообновления,
> службу печати и телефонный микрофон Bluetooth-гарнитур** и переключает схему питания в
> *Ultimate Performance* на ПК/ноутбуках с S3 (или *Balanced + Максимальная производительность* от сети на ноутбуках с S0 Modern Standby). Прочитайте разделы
> [Что именно меняет Yaro](#что-именно-меняет-и-оптимизирует-yaro) и [Опции](#конфигурация-и-опции-yaro-options) до начала установки.
> Сначала протестируйте установку в виртуальной машине. Вы используете скрипты на свой собственный риск.

---

## Файлы репозитория

| Файл | Описание |
|---|---|
| `autounattend.xml` | Основной файл ответов для чистой автоматической установки Windows 11 с флешки. |
| `Yaro-Remove-Defender-WIM.cmd` | **Офлайн-подготовка `install.wim` ДО установки:** отключает Defender в образе, а также по желанию вырезает 40+ встроенных UWP-приложений + `Recall`, перепаковывает/сжимает образ Pro (`dism /Export-Image`) и отдельным вопросом предлагает необратимую очистку WinSxS (`/StartComponentCleanup /ResetBase`). |
| `Yaro-Apply.cmd` | Применяет оптимизации Yaro к уже установленной рабочей Windows 11. |
| `Yaro-DNS.cmd` | **(По желанию)** Раздельно замеряет UDP 53, TCP 443/TLS и полный DoH HTTPS отклик до популярных DNS и вашего роутера/DHCP, выбирает быстрейший по DoH и по подтверждению настраивает IPv4 + IPv6 + строгий шифрованный DoH (`AllowFallbackToUdp = False` по умолчанию, опциональный режим `[F]` с откатом на UDP). |
| `Yaro-Minimize-Codex.cmd` | **(По желанию)** Однократно сворачивает видимое окно десктопного Codex (`OpenAI.Codex` / `ChatGPT.exe`) перед игрой (вернуть можно с панели задач). Использует `scripts/CodexWindow.ps1`; права администратора и фоновые службы не нужны. Полезно, если WPR-трасса показывает GPU-нагрузку / пики DPC `nvlddmkm.sys` при открытом окне Codex. |
| `Yaro-Performance.cmd` | **(По желанию)** Запускает read-only аудит системы, нагрузки GPU, счётчиков DPC/ISR, таймаута меню загрузки BCD, подкачки, политик Проводника/Поиска и `RSS`/`EEE` проводного Ethernet через `scripts/YaroPerformance.ps1` (`-Mode Audit`). Из повышенного x64 PowerShell `YaroPerformance.ps1` позволяет обратимо применять и откатывать отдельные твики (`-Mode Apply` / `-Mode Restore`: `Power`, `Pagefile`, `Explorer`, `Search`, `Boot`, `Ethernet`, `RSS`). |
| `Yaro-Trace.cmd` | **(По желанию)** Инструмент профилирования на базе встроенного Microsoft `wpr.exe` (Windows Performance Recorder) и `WPA`: по умолчанию пишет в кольцевой буфер в RAM (не нагружает диск и идеален для ловли редких фризов и замеров `DiskIO`/`FileIO`), плюс режим `-filemode` с таймером; сам по себе систему не меняет и в фоне не висит. |
| `scripts/Remove-Defender-Live.cmd` | Пошаговое отключение Defender на уже работающей установленной системе. |
| `scripts/CodexWindow.ps1` | Скрипт PowerShell для `Yaro-Minimize-Codex.cmd` (`-Action Check\|Minimize\|Restore`). |
| `scripts/YaroPerformance.ps1` | Скрипт аудита и обратимой тонкой настройки (PowerShell 5.1) с резервными копиями в `HKLM:\SOFTWARE\Yaro\PerformanceV1`. |
| `scripts/Specialize.ps1` | Системный этап: удаление UWP-приложений, настройка служб, оптимизация реестра и сети. |
| `scripts/FirstLogon.ps1` | Пользовательский этап: отклик интерфейса, проводник, схема Ultimate Performance. |
| `scripts/YaroCommon.ps1` | Конфигурационный файл переключателей `$true` / `$false` для обоих этапов. |
| `scripts/SetWallpaper.ps1` | Установка фирменных минималистичных обоев Yaro на рабочий стол. |
| `scripts/Test-YaroRepo.ps1` | Валидатор репозитория и автосинхронизатор `autounattend.xml` (флаг `-Sync` выравнивает переводы строк и синхронизирует встроенные скрипты; автоматически запускается в GitHub Actions CI). |
| `assets/` | Баннеры, логотипы и обои 1920×1080 «тетрадный лист» (светлые и тёмные оттенки). |

---

## Пошаговое руководство по чистой установке (Рекомендуется)

Установка занимает около 10–15 минут и проходит полностью автоматически.

### Шаг 1. Скачайте официальный ISO-образ Windows 11
1. Перейдите на официальный сайт: [microsoft.com/software-download/windows11](https://www.microsoft.com/software-download/windows11).
2. В разделе **«Загрузка образа диска Windows 11 (ISO) для устройств x64»** выберите нужную редакцию и язык **English (United States)** — файл `autounattend.xml` настроен на язык интерфейса `en-US` (`UILanguage`). *(Если вы используете одноязычный русский образ `ru-RU`, замените `en-US` в `autounattend.xml` в секциях `Microsoft-Windows-International-Core-WinPE` и `Microsoft-Windows-International-Core`, иначе установщик выдаст ошибку языка.)*
3. Скачайте файл `.iso` на компьютер.

### Шаг 2. Запишите установочную флешку через Rufus
1. Вставьте чистую USB-флешку объемом от 8 ГБ.
2. Скачайте бесплатную утилиту [Rufus](https://rufus.ie).
3. В Rufus выберите вашу флешку и укажите скачанный `.iso` образ.
4. Выставьте параметры:
   * Схема раздела: **GPT**
   * Целевая система: **UEFI (non CSM)**
   * Файловая система: **NTFS**
5. Нажмите **«Старт»**.
6. **ВАЖНО:** Когда Rufus откроет всплывающее окно *«Windows User Experience»* (с предложением убрать требования к TPM/RAM/аккаунту), **СНИМИТЕ ВСЕ ГАЛОЧКИ**! Файл ответов Yaro (`autounattend.xml`) уже содержит в себе все необходимые обходы и настройки. Галочки Rufus могут конфликтовать со скриптом.

### Шаг 3. Скопируйте файл ответов Yaro на флешку
1. Скачайте файл **`autounattend.xml`** из этого репозитория.
2. Скопируйте его в **самый корень вашей флешки** (рядом с папками `boot`, `efi`, `sources`).
   *(Путь должен быть именно `E:\autounattend.xml`, а не в подпапке).*
3. Имя локального администратора зафиксировано как `User`. Не включайте создание пользователя в Rufus и не добавляйте другие файлы ответов. Часовой пояс и параметры Yaro можно настроить в файле проекта до копирования.
4. Из папки проекта проверьте флешку командой `powershell.exe -NoProfile -File .\scripts\Test-YaroMedia.ps1 -MediaRoot E:\`, подставив её букву. Скрипт сверяет SHA-256 XML с проектом и проверяет распространённые пути конфликтующих файлов. Содержимое WIM и другие носители он не проверяет.

### Шаг 4. (Опционально, но рекомендуется) Отключите Defender ДО установки
Если вы хотите, чтобы антивирус Microsoft Defender гарантированно никогда не запускался и не грузил систему (`Specialize.ps1` выставляет только политики Defender, так как на живой ОС службы защищены Tamper Protection / PPL):
1. Запустите скрипт **`Yaro-Remove-Defender-WIM.cmd`** от имени Администратора.
2. Скрипт сам найдёт доступный для записи `sources\install.wim` на флешке (пропуская виртуальные ISO-приводы), выберет редакцию **Windows 11 Pro** (её ставит `autounattend.xml`) и отключит службы, драйверы ядра и `TamperProtection` прямо в реестре образа (номер `ControlSet` определяется автоматически через `Select\Current`).
3. Подробный разбор смотрите в разделе [Полное отключение Defender](#полное-отключение-windows-defender-гайд).

### Шаг 5. Загрузитесь с флешки и запустите установку
1. Перезагрузите компьютер и вызовите меню загрузки (**Boot Menu**).  
   *Обычно это клавиша **F12**, **F11**, **F8**, **Esc** или **Fn+F12** при включении ПК.*
2. Выберите вашу USB-флешку с пометкой **UEFI**.
3. Установщик Windows стартует автоматически. Единственный шаг, где потребуется ваше участие — **выбор диска/раздела для установки**:
   * Внимательно выберите системный диск (SSD), при необходимости отформатируйте его и нажмите «Далее».
4. **Всё остальное Windows сделает сама:**
   * Пропустит экраны создания учетной записи Microsoft, вопросы конфиденциальности, рекламу, выбор региона и требований к интернету.
   * При чистой установке создаётся один локальный администратор `User` с пустым паролем. Если Windows показывает экран входа, выберите `User` и нажмите Enter. Постоянный автовход не настроен. Встроенные отключённые записи Windows сохраняются.
   * При первом входе Yaro проверяет, что сеанс принадлежит единственной включённой локальной записи `User`. При несовпадении пользовательский этап останавливается. Результат записывается в `%SystemRoot%\Setup\Scripts\Yaro\LocalAccount.txt`. Существующие профили и пароли не меняются.
   * **Безопасность.** Любой человек у компьютера сможет войти администратором. Ограничение для пустых паролей оставлено включённым. Политика `NoConnectedUser=1` запрещает добавлять и привязывать Microsoft-аккаунты через параметры Windows. Это может затронуть единый вход в приложения. Чтобы снова разрешить привязку, откройте `secpol.msc` → Локальные политики → Параметры безопасности → Учётные записи → Блокировать учётные записи Майкрософт и отключите эту политику. Для защиты физического доступа задайте пароль.

#### Если после перезагрузки появилось прежнее имя или почта

1. После установки извлеките флешку. Проверьте список пользователей слева внизу. Ищите `User`. Для прежней учётной записи используйте её параметры входа или [восстановление доступа Microsoft](https://support.microsoft.com/en-us/windows/security/identity-signin/troubleshoot-problems-signing-in-to-windows).
2. Если в списке только прежний профиль, удерживайте Shift при выборе **Питание → Перезагрузка**. При наличии пункта **Использовать другую операционную систему** выберите новую установку. Для отдельных загрузчиков UEFI проверьте меню загрузки компьютера. Сохраните все разделы и записи загрузчика.
3. После входа запустите `powershell.exe -NoProfile -File .\scripts\YaroBoot.ps1` из папки проекта. Для чтения BCD нужны права администратора. Проверка ищет следы установки Yaro с USB и сравнивает SID текущего пользователя со стандартным `User`. Удалённые журналы или переименование пользователя могут повлиять на результат.
4. Проверьте **msconfig → Загрузка**. Назначайте текущую ОС основной только убедившись, что загрузилась нужная Windows. Если установка одна, проверьте наличие `autounattend.xml` в корне исходной флешки. Запускать все CMD подряд не требуется. `Yaro-Apply.cmd` работает с существующей системой и не создаёт пользователя.

### Шаг 6. Первые действия после установки
1. **Установите драйверы:** установите драйвер чипсета, сетевой карты и видеокарты (NVIDIA/AMD/Intel) с сайта производителя. Yaro блокирует автоматическую загрузку случайных версий драйверов через Windows Update, чтобы исключить конфликты.
2. **Запустите `Yaro-Apply.cmd` (Рекомендуется):**
   * Скачайте репозиторий (кнопка *Code → Download ZIP* или скопируйте папку со скриптами с флешки) и запустите **`Yaro-Apply.cmd`** от имени Администратора.
   * **Зачем это нужно:** установщики Intel и видеодрайверов часто незаметно возвращают свои службы телеметрии и фонового сбора данных. Запуск `Yaro-Apply.cmd` создаст контрольную точку восстановления, зачистит телеметрию Intel/OEM, окончательно зафиксирует схему питания *Ultimate Performance* и применит настройки профиля к текущему пользователю (текущие обои рабочего стола сохраняются, если не включить `$SetWallpaper = $true` в `scripts/YaroCommon.ps1`).
3. **Просмотр фото и Ножницы (при необходимости):**
   * При установке с `autounattend.xml` или запуске `Yaro-Apply.cmd` классический быстрый «Просмотр фотографий Windows» (13 форматов) уже регистрируется автоматически (`$EnablePhotoViewer = $true`).
   * Если в вашем образе Windows отсутствовали Ножницы (Snipping Tool) или вы не применяли Yaro и не открываются фото:
     * **Классический быстрый просмотр фото** (PowerShell от админа):
       ```powershell
       $k = 'HKLM:\SOFTWARE\Microsoft\Windows Photo Viewer\Capabilities\FileAssociations'; foreach ($e in '.jpg','.jpeg','.png','.bmp','.gif','.tiff') { Set-ItemProperty -Path $k -Name $e -Value 'PhotoViewer.FileAssoc.Tiff' }
       ```
     * **Ножницы (Snipping Tool)**:
       ```cmd
       winget install 9MZ95KL8MR0L --accept-package-agreements --accept-source-agreements
       ```
4. **Проверьте логи:** в папке `%SystemRoot%\Setup\Scripts\Yaro\` находятся журналы чистой установки (`Specialize.log` и `FirstLogon.log`), а при запуске `Yaro-Apply.cmd` — также `%LOCALAPPDATA%\Yaro\FirstLogon.log`.
5. **Активация:** откройте *Параметры → Система → Активация* и введите свой лицензионный ключ Windows 11 Pro.
6. ***(По желанию)* Быстрый DNS + DoH:** запустите **`Yaro-DNS.cmd`** — скрипт проверит реальную задержку до вашего текущего DNS-сервера (роутера/DHCP) и публичных серверов, покажет самый быстрый и установит его (IPv4 + IPv6 + шифрование *DoH On automatic*) **только** если вы подтвердите выбор (`Y` / `Да`). *(По умолчанию Yaro ваш DNS не трогает — решение полностью за вами.)*
7. ***(По желанию)* Диагностика микрофризов и DPC (`WPR` / `WPA`):** если в игре или системе появляются микрофризы/подвисания, запустите **`Yaro-Trace.cmd`** от имени Администратора — по умолчанию он использует **кольцевой буфер в RAM** (не нагружает и не переполняет диск, можно спокойно дождаться редкого фриза и сразу сохранить последние секунды в `Desktop\Yaro-Traces\*.etl`), а при нехватке ОЗУ можно переключиться на запись на диск (`-filemode`) с таймером; открывает трейс в официальном **Windows Performance Analyzer** (`9N0W1B2BXGNZ`, ставится из меню скрипта через `winget`). *Это инструмент диагностики по запросу — он ничего не меняет в системе и не работает в фоне.*
8. ***(По желанию)* Аудит системы и обратимые настройки (`Yaro-Performance.cmd`):** двойной клик по **`Yaro-Performance.cmd`** запускает безопасную проверку без изменений: активная схема питания и AC `PERFEPP`, таймаут меню загрузки при наличии нескольких ОС, режим файла подкачки, политики Проводника/Поиска, `RSS`/`EEE` проводного Ethernet, топ потребителей GPU и счётчики DPC/ISR. Из повышенного 64-битного PowerShell через `scripts\YaroPerformance.ps1` можно точечно применять и откатывать настройки с бэкапом (поддерживается `-WhatIf`):
   ```powershell
   # Только диагностика без изменений
   .\scripts\YaroPerformance.ps1 -Mode Audit

   # Обратимые настройки (AC EPP = 0, автоматическая подкачка, отключение EEE, перенос базы RSS с CPU 0)
   .\scripts\YaroPerformance.ps1 -Mode Apply -Feature Power,Pagefile,Explorer,Search
   # Проверка без записи. Таймаут 5 с допустим только при подтверждённой текущей ОС по умолчанию.
   .\scripts\YaroPerformance.ps1 -Mode Apply -Feature Boot -WhatIf
   .\scripts\YaroPerformance.ps1 -Mode Apply -Feature Ethernet,RSS -InterfaceIndex <ifIndex_из_Audit>

   # Откат сохранённых изменений (например, только Power при росте нагрева/шума под нагрузкой)
   .\scripts\YaroPerformance.ps1 -Mode Restore -Feature Power
   ```
   *(Если вы пользуетесь десктопным приложением Codex из Microsoft Store на GPU NVIDIA и трассы показывают пики DPC `nvlddmkm.sys` от отрисовки его окна, запускайте **`Yaro-Minimize-Codex.cmd`** перед игрой и не разворачивайте окно во время матча.)*

### Шаг 7. Дополнительная оптимизация и установка софта через CTT (Chris Titus Tech WinUtil)

Для быстрой пакетной установки нужных программ (без рекламы и мусора) и дополнительной тонкой настройки рекомендуется популярная открытая утилита **CTT Windows Utility (WinUtil)** от Криса Титуса:

1. Откройте **PowerShell от имени Администратора** (`Win + X` → *Терминал (Администратор)*).
2. Введите команду:
   ```powershell
   irm https://christitus.com/win | iex
   ```
3. Откроется графическое окно утилиты:
   * **Вкладка «Install» (Установка софта):** отметьте галочками нужные программы (Chrome/Brave, Telegram, Discord, Steam, 7-Zip, VLC, VS Code, OBS Studio) и нажмите **«Install Selected»**. Winget установит всё чисто в тихом режиме.
   * **Вкладка «Tweaks» (Твики):** выберите пресет **Desktop** (для ПК) или **Laptop** (для ноутбука) и нажмите **«Run Tweaks»**. Твики Yaro и CTT отлично дополняют друг друга.
   * **Вкладка «Updates» (Обновления):** выберите режим **«Security (Recommended)»**, чтобы система получала только стабильные патчи безопасности и не ломалась от сырых крупных обновлений.
   * **Совет:** не нажимайте принудительное отключение всех системных служб — службы Windows уже оптимизированы Yaro.

---

## Полное отключение Windows Defender (Гайд)

Многие пользователи сталкиваются с тем, что в Windows 11 Защитник невозможно отключить стандартными твиками: встроенная **«Защита от подделки» (Tamper Protection)** блокирует любые изменения служб даже для учетной записи Администратора и SYSTEM.

В Yaro реализовано два пути полного решения этой проблемы:

```
                                 ┌──────────────────────────────────────────────────┐
                                 │       Как вы хотите отключить Defender?          │
                                 └─────────────────────────┬────────────────────────┘
                                                           │
                        ┌──────────────────────────────────┴──────────────────────────────────┐
                        ▼                                                                     ▼
    ┌────────────────────────────────────────┐                            ┌────────────────────────────────────────┐
    │     ВАРИАНТ 1: ДО УСТАНОВКИ (В WIM)    │                            │    ВАРИАНТ 2: НА УСТАНОВЛЕННОЙ СИСТЕМЕ │
    ├────────────────────────────────────────┤                            ├────────────────────────────────────────┤
    │ ✔ 100% чистый результат без костылей   │                            │ ✔ Без перезаписи флешки                │
    │ ✔ Службы не запустятся НИ РАЗУ         │                            │ ✔ Требуется выключить 2 тумблера в UI  │
    │ ✔ 0 процессов, 0 МБ оперативной памяти │                            │ ✔ Запуск scripts\Remove-Defender-Live  │
    └────────────────────────────────────────┘                            └────────────────────────────────────────┘
```

### Вариант 1. Отключение в образе WIM до установки (100% результат, рекомендуется)

Когда образ Windows находится на флешке в выключенном состоянии, система безопасности ядра Windows ещё не запущена, а драйвер `WdFilter.sys` не активен. Правка реестра в офлайн-режиме проходит со 100% успехом, а сами системные файлы Defender остаются на месте (система остаётся целостной для `sfc`).

1. Запишите флешку через Rufus (как описано в Шаге 2).
2. Нажмите правой кнопкой мыши по файлу **`Yaro-Remove-Defender-WIM.cmd`** → **«Запуск от имени администратора»**.
3. Скрипт сам найдёт доступный для записи `sources\install.wim` на флешке (пропуская read-only приводы ISO) или попросит указать путь. Редакция выбирается автоматически: **только Windows 11 Pro** (`EditionId = Professional`, `Build >= 22000`, работает и на переименованных образах Pro; Home / Pro N / Education / Workstations пропускаются). Если Pro в образе нет, скрипт ничего не меняет.
4. Программа автоматически:
   * Смонтирует образ через утилиту DISM во временный каталог;
   * Загрузит системные кусты реестра `SYSTEM` и `SOFTWARE`;
   * Снимет защиту прав `NT AUTHORITY\SYSTEM` (`SeTakeOwnershipPrivilege` → `FullControl` для Администраторов) с защищённых ключей `wscsvc`, `SecurityHealthService` и `Microsoft Defender\Features` (где лежит `TamperProtection`);
   * Выставит режим **`Start = 4` (Disabled)** для служб `WinDefend`, `WdNisSvc`, `Sense`, `MDCoreSvc`, `webthreatdefsvc`, `webthreatdefusersvc` (`UserServiceFlags = 0`), `wscsvc`, `SecurityHealthService` (только тех, что есть в образе);
   * Отключит драйверы уровня ядра `WdFilter` (перехват файлов), `WdBoot` (ранняя загрузка ELAM) и `WdNisDrv` *(критичный загрузочный драйвер `MsSecCore` не затрагивается)*;
   * Применит политики отключения антивируса, выставит `TamperProtection = 0`, подавит уведомления (`Notification_Suppress = 1`), скроет значок в трее и удалит `SecurityHealth` из автозагрузки;
   * Проверит, что все службы (`0x4`) и `TamperProtection` (`0x0`) действительно записались, безопасно выгрузит кусты реестра (до 5 попыток) и сохранит изменения в `install.wim`;
   * Честно напишет итог: **«ГОТОВО!»** (`FAILS = 0`) или **«ГОТОВО С ПРЕДУПРЕЖДЕНИЯМИ»** со списком того, что не удалось. Если реестр образа не выгружается, изменения не сохраняются, а образ остаётся прежним.
5. **Итог:** После установки Windows с этой флешки Защитник **полностью отключён**: процесс `MsMpEng.exe` никогда не появится в Диспетчере задач, диск не будет нагружаться сканированиями, а система освободит 80–150 МБ ОЗУ.

### Вариант 2. Отключение на уже установленной работающей Windows

Если вы уже установили Windows и не хотите переустанавливать систему:
1. Запустите скрипт **`scripts\Remove-Defender-Live.cmd`** от имени Администратора.
2. Скрипт автоматически откроет системное окно настроек *«Безопасность Windows»*.
3. **Вручную переведите в положение «ВЫКЛ» два тумблера:**
   * *Защита в режиме реального времени (Real-time protection)*;
   * *Защита от подделки (Tamper Protection)*.
4. Вернитесь в окно консоли и нажмите любую клавишу: скрипт применит политики, снимет защиту ACL `SYSTEM` со служб `wscsvc` и `SecurityHealthService`, остановит/отключит службы Defender, отключит 4 задачи Defender в Планировщике (`Scheduled Scan`, `Cache Maintenance`, `Cleanup`, `Verification`) и уберёт значок из автозагрузки. Затем он проверит, что Windows действительно дала отключить: если «Защита от подделки» всё ещё включена, вы увидите **«ГОТОВО ЧАСТИЧНО»** со списком проблемных пунктов.
5. Перезагрузите компьютер.

---

## Применение к уже установленной Windows (Yaro-Apply.cmd)

Если у вас уже стоит официальная Windows 11, и вы хотите очистить её от мусора и применить оптимизации Yaro:

1. Нажмите **Code → Download ZIP** на странице репозитория и распакуйте архив в удобную папку.
2. Запустите **`Yaro-Apply.cmd`** от имени пользователя, которого хотите настроить (потребуются права Администратора).
3. Скрипт создаст точку восстановления системы, удалит предустановленные UWP-приложения, оптимизирует реестр, применит профиль питания *Ultimate Performance* и ускорит меню.
4. Перезагрузите компьютер.

---

## Конфигурация и опции (Yaro options)

Для тонкой настройки системы отредактируйте переменные в блоке `Yaro options` внутри `autounattend.xml` (для чистой установки) или в файле `scripts/YaroCommon.ps1` (для `Yaro-Apply.cmd`). Значение `$true` включает твик, `$false` — отключает.

| Переключатель | По умолчанию | Описание |
|---|:---:|---|
| `$DisableDefender` | `$true` | Отключает политики Microsoft Defender (`MDCoreSvc`, `webthreatdef*`, `wscsvc`, `SecurityHealthService` и `Sense.Client`), скрывает значок из трея, убирает `SecurityHealth` из автозагрузки и отключает 4 задачи Defender *(на живой ОС снимает ACL-защиту с `wscsvc`/`SecurityHealthService`; для полного отключения служб и драйверов используйте Шаг 4 WIM или `Remove-Defender-Live.cmd`)*. |
| `$DisableSmartScreen` | `$true` | Отключает фильтр SmartScreen (`AppHost`, проверку зоны загруженных файлов / `Attachments`, SmartScreen в Edge) и Smart App Control (`VerifiedAndReputablePolicyState = 0`). |
| `$SilentUAC` | `$true` | Программы запускаются с правами администратора без затемнения экрана и всплывающего окна подтверждения. |
| `$PauseUpdates` | `$true` | Отключает автоматическое обновление и замораживает обновления до 2077 года (Ghost Pause), отключает задачи UpdateOrchestrator/WaaSMedic и службу `UsoSvc`, сохраняя работу Store и `winget`. При смене на `$false` и повторном запуске `Yaro-Apply.cmd` чисто снимает паузу и возвращает оркестрацию WU, сохраняя запрет автодрайверов. |
| `$DisablePrinting` | `$true` | Отключает `Spooler`, `PrintNotify`, `PrintWorkflowUserSvc` и задачи очистки очереди печати (если у вас нет принтера). |
| `$DisableBtHandsFree` | `$true` | **Защита звука Bluetooth:** отключает режим гарнитуры Hands-Free. В играх со звуковым чатом (CS2, Discord, Grounded) звук в AirPods/наушниках остаётся кристально чистым Hi-Fi Stereo (48 кГц). |
| `$DisableVPN` | `$false` | Отключает встроенные службы VPN (`RasMan`, `RasAuto`, `SstpSvc`). По умолчанию `$false` (службы в режиме «Вручную» не тратят ОЗУ в простое, сохраняя работу PPPoE, Radmin VPN, Hamachi и L2TP/OpenVPN). |
| `$DisableWindowsAI` | `$true` | Удаляет приложение Copilot, вырезает payload `Recall` через DISM, отключает `WSAIFabricSvc` и задачи `WindowsAI`, а также ограничивает политиками `ClickToDo`, `SettingsAgent`, ИИ в Блокноте/Paint/Edge (`Copilot*`, `ComposeInline`, `GenAILocalFoundationalModelSettings`) и сохранение снимков *(в 26H2 встроенные `CoreAI`/`AIFabric.CBS` помечены ОС как `NonRemovable` и остаются неактивными за этими политиками)*. |
| `$DebloatEdge` | `$true` | Отключает боковую панель Copilot/Bing, Shopping Assistant, Rewards, рекомендации, Game Assist, криптокошелёк, Follow/Workspaces, встроенный DNS-клиент, автозапуск, фоновый режим и телеметрию Edge через политики, сохраняя службы и задачи `edgeupdate`/`edgeupdatem` для обновлений безопасности `WebView2 Evergreen`. |
| `$RemoveOneDrive` | `$true` | Удаляет OneDrive через `OneDriveSetup.exe`, блокирует политики синхронизации, отключает `OneSyncSvc` и `CloudBackupRestoreSvc`, переводит `CldFlt` в Manual и отключает задачи `CloudRestore` / `AppListBackup` / автообновление OneDrive. |
| `$EnablePhotoViewer` | `$true` | Регистрирует классический быстрый «Просмотр фотографий Windows» для `.jpg`, `.png`, `.bmp`, `.gif`, `.ico` и др. |
| `$DisableTransparency` | `$true` | Отключает прозрачность Acrylic/Mica окон и панели задач (`EnableTransparency = 0`) для более резкого отклика интерфейса и разгрузки iGPU/DWM. |
| `$DisableBgApps` | `$true` | Запрещает UWP-приложениям из Microsoft Store работать в фоне (`AppPrivacy\LetAppsRunInBackground = 2` на уровне ПК и `GlobalUserDisabled = 1` для пользователя). |
| `$PreferIPv4` | `$true` | Задаёт приоритет IPv4 над IPv6 (`DisabledComponents = 32`), не отключая IPv6 полностью (безопасно для WSL2 и игр). |
| `$DisableSearchIndex` | `$true` | Отключает службу индексирования `WSearch` и задачу `IndexerAutomaticMaintenance` (поставьте `$false`, если пользуетесь встроенным поиском Windows вместо Everything). |
| `$DisableHibernation` | `$false` | Полностью отключает гибернацию (`powercfg /h off`) для экономии места на десктопах. *Быстрый запуск (`HiberbootEnabled = 0`) отключается всегда.* |
| `$RemoveIntelApp` | `$false` | Удаляет `AppUp.IntelGraphicsExperience` (Intel Graphics Command Center) и службу `igccservice`. *Служба `igfxCUIService2.0.0.0` старой панели Intel HD Graphics (её приложение Yaro удаляет) переводится в «Вручную» всегда.* |
| `$ArgonPerformance` | `$true` | Комплекс твиков производительности: план *Ultimate Performance* с минимальной частотой CPU 5%, `PERFEPP` 25/50 (AC/DC), `ASPM = 0` от сети, `DISKIDLE = 0`, отключение сна NVMe APST от сети *(на ноутбуках с S0 Modern Standby — Intel 11–15 gen / Ryzen 6000+ — автоматически выбирает `Balanced` + «Максимальная производительность» от сети и сохраняет `ASPM`/сон NVMe ради холодного сна `S0ix`; этот же режим используется при `$false`)*; Game Mode, HAGS (`HwSchMode = 2`), Windowed Games + VRR, `GlobalTimerResolutionRequests = 1`, отключение `WakeOn*`, отключение лишних ядерных ETW AutoLogger, `SystemResponsiveness = 10`, `MMCSS\Tasks\Games` (`GPU Priority = 8`, `Priority = 6`), `Win32PrioritySeparation = 0x26`, `NTFS memoryusage = 2` (при ≥12 ГБ ОЗУ), без коротких имён 8.3. |
| `$ForceMSI` | `$false` | Переводит видеокарту, накопители NVMe, USB-контроллеры, HD Audio (`HDAudBus`) и сетевые карты в режим прерываний MSI (Message Signaled Interrupts) для снижения DPC-задержек. |
| `$DisableNetworkCoalescing` | `$false` | **(По желанию)** Отключает `*PacketCoalescing` сетевых карт и Wi-Fi `RSC` (Receive Segment Coalescing). По умолчанию `$false` (значения драйвера снижают нагрузку на CPU при скачивании игр и Docker-образов; включайте только при воспроизводимых скачках задержки на конкретном адаптере). |
| `$DisableAudioIdleSleep` | `$false` | **(По желанию)** Обнуляет `PerformanceIdleTime` драйверов HDA/HDMI-аудио. По умолчанию `$false` (включайте только если аудиовыход щёлкает или «проглатывает» начало звука после паузы). |
| `$DisableUsbPowerSaving` | `$false` | **(По желанию)** Отключает энергосбережение USB (`SUB_USB` selective suspend/LPM от сети и `MSPower_DeviceEnable` на S3-хостах). По умолчанию `$false`, чтобы USB-контроллеры не мешали процессору уходить в глубокие C-states в простое (включайте только при отвалах конкретной USB-периферии). |
| `$SetWallpaper` | `$null` *(авто: `$true` USB / `$false` `Yaro-Apply`)* | Автоматическая установка фирменных минималистичных обоев Yaro. По умолчанию `$null` (автовыбор: включено при чистой установке с флешки, выключено в `Yaro-Apply.cmd`, чтобы сохранить текущие обои; можно задать `$true` или `$false` принудительно). |

---

## Что именно меняет и оптимизирует Yaro

### Удаляемый софт, ИИ и мусор
* Полностью вырезаются 40+ удаляемых рекламных и партнёрских пакетов (`Specialize.ps1` и `FirstLogon.ps1`): Clipchamp, Microsoft News, Weather, Feedback Hub, DevHome, Bing Search, Copilot, Edge GameAssist, Cortana, Solitaire, Office Hub, People, CrossDevice, новый Outlook и потребительские промо-пакеты, а также удаляемые FOD (QuickAssist, MathRecognizer, `Hello.Face*`, `OneCoreUAP.OneSync`, StepsRecorder, устаревший `VBSCRIPT`; постоянные пакеты ОС вроде `Sense.Client` или `NonRemovable` `CoreAI` в 26H2 не ломают CBS и ограничиваются политиками/службами). Дополнительно офлайн включает `.NET Framework 3.5` (`NetFx3`) при наличии `sources\sxs`.
* Блокируется скрытый самовозврат приложений планировщиком `UScheduler` / `UScheduler_Oobe` (`DevHomeUpdate`, `CrossDeviceUpdate`, `TFLUpdate`, `OutlookUpdate`) после выхода в сеть, очищаются закрепления меню Пуск при чистой установке и скрываются рекламные баннеры аккаунта Microsoft.
* Рекламный идентификатор отключён политикой для всех пользователей (`AdvertisingInfo\DisabledByGroupPolicy`), а сайты и приложения не получают список языков Windows (`HttpAcceptLanguageOptOut`).
* Отключены сбор телеметрии (в т.ч. `AdvertisingInfo`, `TIPC`, `TailoredExperiences`, `Start_TrackProgs`, `Start_TrackDocs`, `Siuf`), runtime-трассировка и сэмплинг `AppCompat` / `AppDeviceInventory` (`AITEnable = 0`, `DisableInstallTracing`, `DisableAPISampling`, `DisableApplicationFootprint`, `DisableInventory`, `DisablePCA`, `DisableUAR`), загрузка облачных конфигов OneSettings (`DisableOneSettingsDownloads = 1`, `LimitDiagnosticLogCollection = 1`, `LimitDumpCollection = 1`), реклама Spotlight на экране блокировки (`DisableWindowsSpotlightFeatures`, `RotatingLockScreenEnabled = 0`), блок «Рекомендуем» в меню Пуск (`HideRecommendedSection`, `HideRecommendedPersonalizedSites`, `HideRecentlyAddedApps`), промо в окне «Поделиться» (`DisableShareAppPromotions`), онлайн-подсказки в Параметрах (`AllowOnlineTips = 0`), стриминг шрифтов (`EnableFontProviders = 0`), загрузка ML-моделей `StorageHealth` (`AllowDiskHealthModelUpdates = 0`), синхронизация и 26H2-бэкап настроек (`SettingSync` / `EnableWindowsBackup = 0`), облачный буфер (`AllowCrossDeviceClipboard = 0`), `FindMyDevice`, служба `whesvc`, геолокация `lfsvc`, доступ Поиска к геолокации (`AllowSearchToUseLocation = 0`), счётчик трафика `DusmSvc`, пользовательские политики `CrossDeviceResume` (`IsResumeAllowed = 0`, `IsOneDriveResumeAllowed = 0`), зависания `WerSvc` / `WerFault.exe` при вылете игр (`Disabled = 1`, `DontShowUI = 1`, ядерные минидампы BSoD сохраняются), защитная куча Fault Tolerant Heap (`FTH\Enabled = 0`) и задачи телеметрии `Flighting` / `CEIP` / `Diagnosis` / `DeviceDirectoryClient` / `input`.
* Меньше фоновой работы и сетевой шум: Delivery Optimization переведён в официальный режим Simple (`DODownloadMode = 99` — прямой HTTP без P2P и без обращений к облаку DO, кеш ограничен 1 ГБ), отключены фоновые автообновления Store/MSIX и архивация приложений (`AutoDownload = 2`, `AllowAutomaticAppArchiving = 0`, `DisableBackgroundAutoUpdates = 1`; вручную Store и `winget` работают), закреплён лимит паузы обновлений `FlightSettingsMaxPauseDays = 20000` и чистый OOBE (`AllowOOBEUpdates = 0`, `DisablePrivacyExperience = 1`), отключены LLMNR (`EnableMulticast = 0`), mDNS (`EnableMDNS = 0`), NetBIOS (`DNSClient\EnableNetbios = 0` + `lmhosts = 4` + `EnableLMHOSTS = 0`), ICMP Redirect (`EnableICMPRedirect = 0`), `ISATAP` / `6to4` / `Teredo`, облачные push-уведомления WNS (`NoCloudApplicationNotification = 1`), службы `IKEEXT` (закрыты порты UDP 500/4500 в простое) и `SharedAccess` (сохраняет NAT-сеть WSL2 при 0 МБ в простое) переведены в `Manual`, отключена мёртвая DCOM-активация `PresenceWriter` (без ошибок Event 10010), отключены ненужные службы (`TermService` / `fDenyTSConnections = 1`, `XboxGipSvc`, `xboxgip`, `GameInputSvc`, `PushToInstall`), а также Windows Hello / PIN (`PassportForWork\Enabled = 0`) и VBS / Целостность памяти (`DeviceGuard\EnableVirtualizationBasedSecurity = 0`, `HVCI\Enabled = 0`) для снижения накладных расходов.

### Скорость, отклик и интерфейс
* **Штатная изоляция SvcHost, сжатие памяти и быстрый старт приложений:** сохранена штатная изоляция системных служб в отдельных процессах `svchost` (без принудительного `SvcHostSplitThresholdInKB = 0xffffffff`), чтобы сбой одной службы не ронял соседние на ПК с ≥8–16 ГБ ОЗУ; `SysMain` остаётся активной для **Memory Compression** (`Enable-MMAgent -MemoryCompression`) и штатной предзагрузки страниц при запуске (`ApplicationLaunchPrefetching = True`, ускоряет старт браузера и IDE), тогда как фоновый опережающий запуск приложений отключён (`ApplicationPreLaunch = False`).
* **Права `C:\Windows\Temp` и Reserved Storage:** проверяет и чинит права `C:\Windows\Temp` (защита от ошибок установщиков **2503 / 2502**), отключает резервируемое хранилище (`ShippedWithReserves = 0`), блокирует AutoRun (`NoDriveTypeAutoRun = 255`) и включает режим разработчика (`AllowDevelopmentWithoutDevLicense = 1`).
* **Таймауты сертификатов:** устранена 2-минутная задержка при установке драйверов и программ без интернета или под фильтрацией OCSP за счёт таймаутов `ChainEngine` `2500` / `4000` мс (с сохранением штатной проверки отзыва сертификатов).
* **Проводник и комфорт:** `MenuShowDelay = 0` мс, штатный режим процессов Проводника и задержка автозагрузки (без лишнего расхода RAM на отдельный `explorer.exe` и конкуренции при входе), отключены облачные рекомендации Microsoft Graph в Проводнике (`DisableGraphRecentItems = 1`), принудительная тёмная тема (`AppsUseLightTheme = 0`, `SystemUsesLightTheme = 0`), кнопка «Завершить задачу» на панели задач (`TaskbarEndTask`), классическое контекстное меню Windows 10, открытие на «Этот компьютер» (`LaunchTo = 1`) с `FolderType = NotSpecified` (без медленного анализа мультимедиа; при повторном `Yaro-Apply.cmd` настроенные виды папок сохраняются), скрыты «Главная» и «Галерея», всегда видны расширения файлов (`HideFileExt = 0`), отключено залипание клавиш (`StickyKeys = 506`), отключена акселерация мыши (`MouseSpeed = 0`), отключён Быстрый запуск (`HiberbootEnabled = 0`) и включён подробный BSoD.
* **WSL2 и Docker (для разработчиков):** Yaro сохраняет `SharedAccess = Manual` (NAT-сеть WSL2) и намеренно не перезаписывает пользовательский `%USERPROFILE%\.wslconfig`, так как в актуальном WSL2 по умолчанию уже действует `autoMemoryReclaim=dropCache`. На машинах с 16 ГБ ОЗУ после тяжёлых сборок Docker стоит контролировать возврат памяти процессом `VmmemWSL` через несколько минут после остановки контейнеров и при необходимости ограничить `memory=` в `.wslconfig` с учётом времени прогрева кеша следующей сборки.

---

## Обои Yaro

В комплекте поставляются высококачественные обои в разрешении 1920×1080 («тетрадный лист»), идеально подходящие под светлую и тёмную темы оформления. Нажмите на миниатюру, чтобы просмотреть её в полном размере:

**Светлые темы**

<table>
<tr>
<td align="center"><a href="assets/yaro-wallpaper-paper-real.png"><img src="assets/yaro-wallpaper-paper-real.png" width="280" alt="реалистичная бумага"></a><br><sub>реалистичная бумага</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-white.png"><img src="assets/yaro-wallpaper-white.png" width="280" alt="белые"></a><br><sub>белые</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-cream.png"><img src="assets/yaro-wallpaper-cream.png" width="280" alt="бежевые"></a><br><sub>бежевые</sub></td>
</tr>
<tr>
<td align="center"><a href="assets/yaro-wallpaper-yellow.png"><img src="assets/yaro-wallpaper-yellow.png" width="280" alt="жёлтые"></a><br><sub>жёлтые</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-grid.png"><img src="assets/yaro-wallpaper-grid.png" width="280" alt="в клетку"></a><br><sub>в клетку</sub></td>
<td></td>
</tr>
</table>

**Тёмные темы**

<table>
<tr>
<td align="center"><a href="assets/yaro-wallpaper-dark-night.png"><img src="assets/yaro-wallpaper-dark-night.png" width="280" alt="ночное небо"></a><br><sub>ночное небо</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-plum.png"><img src="assets/yaro-wallpaper-dark-plum.png" width="280" alt="слива"></a><br><sub>слива</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-ocean.png"><img src="assets/yaro-wallpaper-dark-ocean.png" width="280" alt="океан"></a><br><sub>океан</sub></td>
</tr>
<tr>
<td align="center"><a href="assets/yaro-wallpaper-dark-forest.png"><img src="assets/yaro-wallpaper-dark-forest.png" width="280" alt="лес"></a><br><sub>лес</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-cocoa.png"><img src="assets/yaro-wallpaper-dark-cocoa.png" width="280" alt="какао"></a><br><sub>какао</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-paper-real.png"><img src="assets/yaro-wallpaper-dark-paper-real.png" width="280" alt="чёрная бумага"></a><br><sub>чёрная бумага</sub></td>
</tr>
<tr>
<td align="center"><a href="assets/yaro-wallpaper-dark-navy.png"><img src="assets/yaro-wallpaper-dark-navy.png" width="280" alt="тёмно-синие"></a><br><sub>тёмно-синие</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-graphite.png"><img src="assets/yaro-wallpaper-dark-graphite.png" width="280" alt="графит"></a><br><sub>графит</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-grid.png"><img src="assets/yaro-wallpaper-dark-grid.png" width="280" alt="чёрные в клетку"></a><br><sub>чёрные в клетку</sub></td>
</tr>
</table>

---

## Лицензия и отказ от ответственности

* Проект распространяется по лицензии [MIT](LICENSE).
* Проект не связан с Microsoft Corporation. Windows является зарегистрированным товарным знаком Microsoft.
