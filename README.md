<p align="center"><img src="assets/yaro-banner.png" alt="Yaro — Windows 11, distilled" width="100%"></p>

# Yaro — lean Windows 11 from the official ISO

**English** | [Русский](README.ru.md)

Yaro transforms a clean installation of the **official** Windows 11 into a lean, quiet, and blazing fast system:
free of ads and pre-installed bloatware, with minimal telemetry and background overhead, tuned for
peak gaming performance and a seamless developer workflow (Python, WSL2, Docker).

This repository contains **no pirated Windows files**. You download Windows directly from Microsoft's servers; Yaro is an automated answer file (`autounattend.xml`) and curated scripts that optimize the OS during and after setup.

> [!WARNING]
> By default Yaro **disables Microsoft Defender, SmartScreen, UAC prompts, automatic updates,
> print spooler and Bluetooth headset hands-free mic** and activates the
> *Ultimate Performance* power plan on desktops/S3 laptops (or *Balanced + Best Performance* on AC for Modern Standby S0 laptops). Read
> [What Yaro changes](#detailed-optimizations-breakdown) and [Options](#configuration-and-options-yaro-options) before installing.
> Try it in a virtual machine first. Use at your own risk.

---

## Repository Files

| File | Description |
|---|---|
| `autounattend.xml` | Primary answer file for fully unattended clean install from a USB stick. |
| `Yaro-Remove-Defender-WIM.cmd` | **Automated offline image builder:** disables Defender directly in `install.wim` BEFORE setup, optionally strips 40+ UWP bloatware apps & `Recall` offline, repacks/compresses Pro `install.wim` (`dism /Export-Image`), and independently asks whether to run irreversible WinSxS `/StartComponentCleanup /ResetBase`. |
| `Yaro-Apply.cmd` | Applies Yaro debloat and optimizations to an existing, already installed Windows 11. |
| `Yaro-DNS.cmd` | **(Optional)** Benchmarks UDP 53, TCP 443/TLS, and real DoH HTTPS latency to popular DNS providers and your router/ISP DNS, ranks by DoH performance, and configures IPv4 + IPv6 + strict encrypted DoH (`AllowFallbackToUdp = False` by default, optional `[F]` fallback toggle) if you confirm. |
| `Yaro-Minimize-Codex.cmd` | **(Optional)** Minimizes one visible window of the packaged Codex desktop app (`OpenAI.Codex` / `ChatGPT.exe`) before a game (restore it from the taskbar). Requires `scripts/CodexWindow.ps1`; no admin rights or background service needed. Useful when WPR traces show GPU / `nvlddmkm.sys` DPC activity from an open Codex window. |
| `Yaro-Performance.cmd` | **(Optional)** Runs a read-only system, GPU engine, DPC/ISR, BCD boot timeout, pagefile, and Ethernet RSS/EEE audit via `scripts/YaroPerformance.ps1` (`-Mode Audit`). From elevated 64-bit PowerShell, `YaroPerformance.ps1` also provides opt-in reversible (`-Mode Apply` / `-Mode Restore`) tuning (`Power`, `Pagefile`, `Explorer`, `Search`, `Boot`, `Ethernet`, `RSS`). |
| `Yaro-Trace.cmd` | **(Optional)** Diagnostic profiler powered by built-in Microsoft `wpr.exe` (Windows Performance Recorder) and `WPA`: defaults to circular RAM buffer mode (zero disk load while waiting for rare stutters, ideal for `DiskIO`/`FileIO` traces), plus timed `-filemode`; does not change system settings or run in the background. |
| `scripts/Remove-Defender-Live.cmd` | Step-by-step Defender disabler on an active, running Windows system. |
| `scripts/CodexWindow.ps1` | PowerShell helper invoked by `Yaro-Minimize-Codex.cmd` (`-Action Check\|Minimize\|Restore`). |
| `scripts/YaroPerformance.ps1` | PowerShell 5.1 audit & reversible performance/latency tuning helper with registry backups in `HKLM:\SOFTWARE\Yaro\PerformanceV1`. |
| `scripts/Specialize.ps1` | System phase: removes UWP bloatware, tunes services, optimizes registry and networking. |
| `scripts/FirstLogon.ps1` | User phase: instantaneous UI responsiveness, File Explorer tweaks, Ultimate Performance plan. |
| `scripts/YaroCommon.ps1` | Configuration switches (`$true` / `$false`) shared by both setup stages. |
| `scripts/SetWallpaper.ps1` | Sets the signature minimalist Yaro wallpaper on the desktop. |
| `scripts/Test-YaroRepo.ps1` | Repository validator and `autounattend.xml` sync helper (`-Sync` to normalize EOLs & resync embedded scripts; runs automatically in GitHub Actions CI). |
| `assets/` | Banners, logos, and 1920×1080 notebook-paper wallpapers (light and dark themes). |

---

## Step-by-Step Clean Installation Guide (Recommended)

Setup takes around 10–15 minutes and is completely automated.

### Step 1. Download official Windows 11 ISO
1. Go to Microsoft's official download page: [microsoft.com/software-download/windows11](https://www.microsoft.com/software-download/windows11).
2. Under **"Download Windows 11 Disk Image (ISO) for x64 devices"**, select your edition and **English (United States)** — `autounattend.xml` uses `en-US` for Setup UI (`UILanguage`). *(If you build from another single-language ISO such as `ru-RU`, change `en-US` in `autounattend.xml` under `Microsoft-Windows-International-Core-WinPE` and `Microsoft-Windows-International-Core` to match your ISO, or Setup will fail with a language error.)*
3. Download the official `.iso` file.

### Step 2. Flash USB drive using Rufus
1. Insert a clean USB flash drive (8 GB or larger).
2. Download the free [Rufus](https://rufus.ie) utility.
3. Select your USB drive and choose the downloaded Windows 11 `.iso`.
4. Ensure the following settings are selected:
   * Partition scheme: **GPT**
   * Target system: **UEFI (non CSM)**
   * File system: **NTFS**
5. Click **"Start"**.
6. **IMPORTANT:** When Rufus pops up the *"Windows User Experience"* customization dialog (asking to bypass TPM/RAM/online accounts), **UNCHECK ALL BOXES**! Yaro's `autounattend.xml` already handles all bypasses, local account creation, and tweaks. Rufus options can conflict with the automated answer file.

### Step 3. Copy Yaro answer file to USB stick
1. Download **`autounattend.xml`** from this repository.
2. Copy it into the **root directory of your USB flash drive** (alongside `boot`, `efi`, and `sources`).
   *(The path must be `E:\autounattend.xml`, not inside any subfolder).*
3. The local administrator name is fixed as `User`. Leave account creation in Rufus unchecked and avoid additional answer files. Adjust the time zone and Yaro options in the repository copy before copying it to USB.
4. From the repository run `powershell.exe -NoProfile -File .\scripts\Test-YaroMedia.ps1 -MediaRoot E:\` with the correct drive letter. This checks the XML hash and common conflicting answer-file paths on the USB. It does not inspect the WIM or other drives.

### Step 4. (Optional, Recommended) Disable Defender BEFORE setup
If you want Microsoft Defender permanently disabled without any background services or CPU load (`Specialize.ps1` only sets Defender policies, because Tamper Protection / PPL protect live services on an already booted OS):
1. Run **`Yaro-Remove-Defender-WIM.cmd`** as Administrator.
2. The script will automatically locate a writable `sources\install.wim` on your USB stick (skipping read-only mounted ISO drives), pick **Windows 11 Pro** (the edition `autounattend.xml` installs), and disable Defender services, kernel drivers, and `TamperProtection` directly in the offline image (`CurrentControlSet` is auto-detected from `Select\Current`).
3. See [Complete Windows Defender Removal Guide](#complete-windows-defender-removal-guide) below.

### Step 5. Boot from USB and install
1. Restart your PC and press the **Boot Menu** key during startup  
   *(Commonly **F12**, **F11**, **F8**, **Esc**, or **Fn+F12** depending on your motherboard).*
2. Select your USB drive with the **UEFI** prefix.
3. The automated setup starts immediately. The only prompt requiring user interaction is **disk/partition selection**:
   * Carefully choose your target SSD partition, format it if desired, and click "Next".
4. **Windows handles everything else automatically:**
   * Skips Microsoft account creation, privacy questionnaires, region prompts, and internet checks.
   * A clean installation creates one local administrator named `User` with a blank password. If prompted, select `User` and press Enter. Persistent automatic sign-in is not configured. Disabled built-in Windows accounts remain.
   * At first sign-in Yaro checks that the session belongs to the only enabled local account, `User`. A mismatch stops the per-user stage. See `%SystemRoot%\Setup\Scripts\Yaro\LocalAccount.txt`. Existing profiles and passwords are left alone.
   * **Security.** Anyone with physical access can sign in as administrator. The console restriction on blank passwords remains enabled. `NoConnectedUser=1` prevents adding and linking Microsoft accounts through Windows Settings and can affect single sign-on for apps. To allow linking again, disable **Accounts: Block Microsoft accounts** in Local Security Policy → Local Policies → Security Options. Set a password to restrict physical access.

#### If an earlier name or email appears after restart

1. Remove the USB once installation finishes. Check the user list at the bottom left for `User`. For a previous account use its sign-in options or [Microsoft sign-in help](https://support.microsoft.com/en-us/windows/security/identity-signin/troubleshoot-problems-signing-in-to-windows).
2. If only the earlier profile appears, hold Shift while choosing **Power → Restart**. If **Use another operating system** is available, choose the new installation. For separate UEFI boot managers, check the firmware boot menu. Keep the existing partitions and boot entries.
3. After sign-in run `powershell.exe -NoProfile -File .\scripts\YaroBoot.ps1` from the repository. BCD inspection requires administrator rights. This read-only check looks for USB setup markers and compares the current SID with the stock local account. Renamed accounts or removed logs can affect these results.
4. Check **msconfig → Boot**. Confirm that the correct installation is running before making it the default. If only one installation exists, check the original USB for `autounattend.xml` at its root. The CMD tools are optional. `Yaro-Apply.cmd` modifies the running installation and does not create an account.

### Step 6. Post-install steps
1. **Install drivers:** install your chipset, network, and GPU drivers (NVIDIA/AMD/Intel) directly from the manufacturer. Yaro blocks Windows Update from auto-installing generic display drivers to prevent driver collisions.
2. **Run `Yaro-Apply.cmd` (Recommended):**
   * Download the repository (*Code → Download ZIP*, or copy the extracted folder from your USB stick) and run **`Yaro-Apply.cmd`** as Administrator.
   * **Why this is important:** Intel software and GPU driver installers often quietly reintroduce background telemetry and tracking services. Running `Yaro-Apply.cmd` creates a clean System Restore Point, strips newly added Intel/OEM telemetry, reinforces the *Ultimate Performance* power plan, and applies user profile tweaks (your existing desktop wallpaper stays untouched unless you set `$SetWallpaper = $true` in `scripts/YaroCommon.ps1`).
3. **Restore Photo Viewer & Snipping Tool (if needed):**
   * When installing with `autounattend.xml` or running `Yaro-Apply.cmd`, classic fast Windows Photo Viewer (13 image formats) is already registered automatically (`$EnablePhotoViewer = $true`).
   * If your Windows image lacked Snipping Tool or you did not apply Yaro and images do not open:
     * **Classic fast Windows Photo Viewer** (PowerShell as Admin):
       ```powershell
       $k = 'HKLM:\SOFTWARE\Microsoft\Windows Photo Viewer\Capabilities\FileAssociations'; foreach ($e in '.jpg','.jpeg','.png','.bmp','.gif','.tiff') { Set-ItemProperty -Path $k -Name $e -Value 'PhotoViewer.FileAssoc.Tiff' }
       ```
     * **Snipping Tool**:
       ```cmd
       winget install 9MZ95KL8MR0L --accept-package-agreements --accept-source-agreements
       ```
4. **Review logs:** check `%SystemRoot%\Setup\Scripts\Yaro\` (clean install: `Specialize.log` and `FirstLogon.log`) or `%LOCALAPPDATA%\Yaro\FirstLogon.log` (when using `Yaro-Apply.cmd`) for full transcripts.
5. **Activation:** open *Settings → System → Activation* and activate your Windows 11 Pro edition with your digital license or product key.
6. ***(Optional)* Fast DNS + DoH:** run **`Yaro-DNS.cmd`** to benchmark your router/ISP DNS against major public resolvers, see the fastest server for your connection, and apply IPv4 + IPv6 + encrypted *DoH (On automatic)* **only** if you confirm (`Y`). *(Yaro leaves your DNS unchanged by default; you stay in control.)*
7. ***(Optional)* Diagnose stutters or DPC latency (`WPR` / `WPA`):** if a game micro-stutters or an app hangs, run **`Yaro-Trace.cmd`** as Administrator — by default it records into a **circular RAM buffer** (zero disk overhead while waiting for a rare stutter; stop immediately after it happens to save the last seconds to `Desktop\Yaro-Traces\*.etl`), or toggle timed `-filemode` when RAM is tight; opens traces in official Microsoft **Windows Performance Analyzer** (`9N0W1B2BXGNZ`, installable from the script menu via `winget`). *This is an on-demand diagnostic tool — it does not modify system settings or run in the background.*
8. ***(Optional)* Performance audit & reversible session tweaks (`Yaro-Performance.cmd`):** double-click **`Yaro-Performance.cmd`** for a read-only audit of active power plan / AC `PERFEPP`, multi-boot menu timeout, pagefile mode, Explorer/Search policies, wired Ethernet `RSS`/`EEE`, top GPU engines, and DPC/ISR counters. From elevated 64-bit PowerShell, `scripts\YaroPerformance.ps1` lets you selectively apply and restore backed-up tweaks (`-WhatIf` supported):
   ```powershell
   # Audit only (no changes)
   .\scripts\YaroPerformance.ps1 -Mode Audit

   # Optional reversible tweaks (e.g., AC EPP = 0, automatic pagefile, Ethernet EEE off, RSS base off CPU 0)
   .\scripts\YaroPerformance.ps1 -Mode Apply -Feature Power,Pagefile,Explorer,Search
   # Preview only. A 5-second timeout requires the current OS to be the verified default.
   .\scripts\YaroPerformance.ps1 -Mode Apply -Feature Boot -WhatIf
   .\scripts\YaroPerformance.ps1 -Mode Apply -Feature Ethernet,RSS -InterfaceIndex <ifIndex_from_Audit>

   # Revert backed-up changes (for example Power only if sustained thermals/noise rise)
   .\scripts\YaroPerformance.ps1 -Mode Restore -Feature Power
   ```
   *(If you use the packaged Codex desktop app on an NVIDIA GPU and traces show `nvlddmkm.sys` DPC spikes while its window is visible, run **`Yaro-Minimize-Codex.cmd`** before launching your game and keep it minimized during play.)*

### Step 7. Additional Optimization & App Setup with CTT (Chris Titus Tech WinUtil)

For rapid batch installation of essential software (clean, unattended, no adware) and further fine-tuning, we recommend the open-source **CTT Windows Utility (WinUtil)**:

1. Open **PowerShell as Administrator** (`Win + X` → *Terminal (Admin)* or *PowerShell (Admin)*).
2. Run the command:
   ```powershell
   irm https://christitus.com/win | iex
   ```
3. In the graphical window:
   * **"Install" tab:** select your favorite applications (Chrome/Brave, Telegram, Discord, Steam, 7-Zip, VLC, VS Code, OBS Studio) and click **"Install Selected"**. Winget installs them cleanly in the background.
   * **"Tweaks" tab:** select **Desktop** (for desktop PCs) or **Laptop** (for notebooks) and click **"Run Tweaks"**. Yaro and CTT tweaks complement each other seamlessly.
   * **"Updates" tab:** select **"Security (Recommended)"** to defer feature updates and only receive stable security patches.
   * **Tip:** avoid clicking brute-force options like disabling all services — core Windows services are already expertly configured by Yaro.

---

## Complete Windows Defender Removal Guide

In modern Windows 11, Defender is shielded by kernel-level **Tamper Protection** and Protected Process Light (PPL), preventing standard scripts from stopping services or modifying registry keys on a live system.

Yaro provides two robust solutions:

```
                                 ┌──────────────────────────────────────────────────┐
                                 │      How do you want to disable Defender?        │
                                 └─────────────────────────┬────────────────────────┘
                                                           │
                        ┌──────────────────────────────────┴──────────────────────────────────┐
                        ▼                                                                     ▼
    ┌────────────────────────────────────────┐                            ┌────────────────────────────────────────┐
    │    METHOD 1: BEFORE SETUP (IN WIM)     │                            │     METHOD 2: ON ACTIVE RUNNING OS     │
    ├────────────────────────────────────────┤                            ├────────────────────────────────────────┤
    │ ✔ 100% clean, no workarounds needed    │                            │ ✔ No USB re-flashing required          │
    │ ✔ Services NEVER start even once       │                            │ ✔ Requires toggling 2 UI switches      │
    │ ✔ 0 processes, 0 MB RAM overhead       │                            │ ✔ Run scripts\Remove-Defender-Live.cmd │
    └────────────────────────────────────────┘                            └────────────────────────────────────────┘
```

### Method 1. Offline WIM Disabling Before Installation (100% Clean, Recommended)

While the Windows image is dormant on your USB drive, kernel security hooks (`WdFilter.sys`) are not loaded. Modifying the offline registry hive guarantees 100% success, while Defender's system files remain intact for `sfc` integrity.

1. Flash your USB drive via Rufus (as outlined in Step 2).
2. Right-click **`Yaro-Remove-Defender-WIM.cmd`** → **"Run as Administrator"**.
3. The script automatically locates a writable `sources\install.wim` on your USB stick (skipping read-only mounted ISO drives) or prompts for a path. The edition is chosen automatically: **Windows 11 Pro only** (`EditionId = Professional`, `Build >= 22000`, works on renamed Pro images too; Home, Pro N, Pro Education, and Pro for Workstations are skipped). If the image has no Pro edition, nothing is changed.
4. It performs the following unattended actions:
   * Mounts the WIM image using DISM into a temporary directory;
   * Loads the offline `SYSTEM` and `SOFTWARE` registry hives;
   * Unlocks `NT AUTHORITY\SYSTEM`-protected ACL permissions (`SeTakeOwnershipPrivilege` → `FullControl` for Administrators) on `wscsvc`, `SecurityHealthService`, and `Microsoft Defender\Features` (where `TamperProtection` resides);
   * Sets **`Start = 4` (Disabled)** for `WinDefend`, `WdNisSvc`, `Sense`, `MDCoreSvc`, `webthreatdefsvc`, `webthreatdefusersvc` (`UserServiceFlags = 0`), `wscsvc`, and `SecurityHealthService` (only those present in the image);
   * Disables filesystem filter drivers `WdFilter`, `WdBoot` (ELAM), and `WdNisDrv` *(critical boot driver `MsSecCore` is left untouched)*;
   * Applies anti-spyware policies, sets `TamperProtection = 0`, suppresses UX notifications (`Notification_Suppress = 1`), disables SpyNet telemetry, hides systray, and deletes `SecurityHealth` from Run;
   * Verifies that services (`0x4`) and `TamperProtection` (`0x0`) were actually written, safely unloads the offline hives (up to 5 retries), and commits changes into `install.wim`;
   * Reports the real outcome: **"DONE!"** (`FAILS = 0`) or **"DONE WITH WARNINGS"** listing what failed. If the offline registry cannot be unloaded, nothing is saved and the image stays unchanged.
5. **Outcome:** Upon installing Windows from this USB drive, Defender **never runs at all**: `MsMpEng.exe` is completely absent from Task Manager, background disk scanning is eliminated, and you save 80–150 MB of RAM.

### Method 2. Disabling Defender on an Already Installed Windows

If you have already installed Windows and wish to disable Defender without reinstalling:
1. Run **`scripts\Remove-Defender-Live.cmd`** as Administrator.
2. The script launches the native *Windows Security* settings window.
3. **Manually toggle OFF two switches:**
   * *Real-time protection*;
   * *Tamper Protection*.
4. Return to the command prompt and press any key: the script immediately applies policies, unlocks `SYSTEM`-protected service ACLs (`wscsvc` / `SecurityHealthService`), stops/disables Defender services, disables Defender's 4 scheduled tasks (`Scheduled Scan`, `Cache Maintenance`, `Cleanup`, `Verification`), and removes `SecurityHealth` from startup. It then checks which services Windows actually allowed it to disable: if Tamper Protection is still on, you see **"PARTIALLY DONE"** with the exact list of failed items.
5. Restart your computer.

---

## Apply to an Existing Windows Installation (Yaro-Apply.cmd)

If you already have a running Windows 11 installation and want to debloat and optimize it:

1. Click **Code → Download ZIP** on GitHub and extract the archive.
2. Run **`Yaro-Apply.cmd`** from the user account you wish to configure (Administrator privileges required).
3. The script creates a System Restore Point, strips pre-installed UWP apps, tunes registry latency parameters, and enables the *Ultimate Performance* power plan.
4. Restart your computer.

---

## Configuration and Options (Yaro options)

To customize behavior, edit the variables in the `Yaro options` block inside `autounattend.xml` (for clean installs) or inside `scripts/YaroCommon.ps1` (for `Yaro-Apply.cmd`). Set to `$true` to apply or `$false` to skip.

| Option | Default | Description |
|---|:---:|---|
| `$DisableDefender` | `$true` | Disables Microsoft Defender policies (`MDCoreSvc`, `webthreatdef*`, `wscsvc`, `SecurityHealthService`, and `Sense.Client`), hides its tray icon, removes `SecurityHealth` from startup, and disables Defender's 4 scheduled tasks *(unlocking `wscsvc`/`SecurityHealthService` ACLs on live OS; use Step 4 WIM or `Remove-Defender-Live.cmd` for full service/driver removal)*. |
| `$DisableSmartScreen` | `$true` | Disables SmartScreen checks (`AppHost`, downloaded file zone checks / `Attachments`, Edge SmartScreen) and Smart App Control (`VerifiedAndReputablePolicyState = 0`). |
| `$SilentUAC` | `$true` | Elevates administrative programs without dimming the screen or prompting confirmation. |
| `$PauseUpdates` | `$true` | Stops automatic update downloads and pauses updates until year 2077 (Ghost Pause), disables update-orchestrator/WaaSMedic tasks, disables `UsoSvc`, and keeps Microsoft Store and `winget` working. Setting `$false` and re-running `Yaro-Apply.cmd` cleanly exits the pause and re-enables WU orchestration while keeping driver updates blocked. |
| `$DisablePrinting` | `$true` | Disables `Spooler`, `PrintNotify`, `PrintWorkflowUserSvc`, and print cleanup scheduled tasks (useful if you do not own a printer). |
| `$DisableBtHandsFree` | `$true` | **Bluetooth Audio Protection:** disables Hands-Free telephony mode. In games with voice chat (CS2, Discord, Grounded), wireless earbuds (AirPods) stay in pristine Hi-Fi Stereo (48 kHz) rather than telephone mono. |
| `$DisableVPN` | `$false` | Disables legacy dial-up and built-in VPN services (`RasMan`, `RasAuto`, `SstpSvc`). Left `$false` by default (services stay Manual / 0 MB idle RAM so PPPoE, Radmin VPN, Hamachi and L2TP/OpenVPN keep working). |
| `$DisableWindowsAI` | `$true` | Removes Copilot app, removes `Recall` payload via DISM, disables `WSAIFabricSvc` & `WindowsAI` tasks, and restricts `ClickToDo`, `SettingsAgent`, Notepad/Paint/Edge AI (`Copilot*`, `ComposeInline`, `GenAILocalFoundationalModelSettings`), and snapshot saving via policies *(on 26H2, inbox `CoreAI`/`AIFabric.CBS` are OS-marked `NonRemovable` and remain inactive behind these policies)*. |
| `$DebloatEdge` | `$true` | Disables Edge sidebar, Copilot/Bing integrations, Shopping Assistant, Rewards, recommendations, Game Assist, crypto wallet, Follow/Workspaces, built-in DNS client, startup boost, background mode, and telemetry via policies while keeping `edgeupdate`/`edgeupdatem` intact so WebView2 Evergreen keeps receiving security patches. |
| `$RemoveOneDrive` | `$true` | Uninstalls OneDrive (`OneDriveSetup.exe`), blocks sync policies, disables `OneSyncSvc` and `CloudBackupRestoreSvc`, sets `CldFlt` to Manual, and disables `CloudRestore` / `AppListBackup` / OneDrive update tasks. |
| `$EnablePhotoViewer` | `$true` | Registers classic fast Windows Photo Viewer file associations (`.jpg`, `.png`, `.bmp`, `.gif`, `.ico`, etc.). |
| `$DisableTransparency` | `$true` | Turns off Acrylic/Mica window and taskbar transparency (`EnableTransparency = 0`) for snappier menus/Explorer and lower iGPU/DWM load. |
| `$DisableBgApps` | `$true` | Prevents Microsoft Store UWP apps from running in the background (`AppPrivacy\LetAppsRunInBackground = 2` system-wide and `GlobalUserDisabled = 1` per-user). |
| `$PreferIPv4` | `$true` | Prefers IPv4 over IPv6 (`DisabledComponents = 32`) without breaking IPv6 for WSL2 or games. |
| `$DisableSearchIndex` | `$true` | Disables the `WSearch` indexing service and `IndexerAutomaticMaintenance` task (set to `$false` if you rely on built-in Windows search rather than tools like Everything). |
| `$DisableHibernation` | `$false` | Fully disables hibernation (`powercfg /h off`) to save SSD space on desktops. *Fast Startup (`HiberbootEnabled = 0`) is always disabled.* |
| `$RemoveIntelApp` | `$false` | Removes `AppUp.IntelGraphicsExperience` (Intel Graphics Command Center) and disables `igccservice`. *The legacy `igfxCUIService2.0.0.0` (Intel HD Graphics Control Panel, whose UWP app Yaro removes) is always set to Manual.* |
| `$ArgonPerformance` | `$true` | High-performance tuning: *Ultimate Performance* power scheme with a 5% minimum CPU state, `PERFEPP` 25/50 (AC/DC), `ASPM = 0` on AC, `DISKIDLE = 0`, NVMe APST idle off on AC *(automatically switches to `Balanced` + Best Performance on AC and preserves `ASPM`/NVMe sleep on S0 Modern Standby laptops such as Intel 11–15th gen / Ryzen 6000+ so `S0ix` sleep stays cool; also uses `Balanced` + Best Performance when `$false`)*; Game Mode on, HAGS (`HwSchMode = 2`), Windowed Games + VRR optimizations, `GlobalTimerResolutionRequests = 1`, NIC `WakeOn* = 0`, unused kernel ETW AutoLoggers disabled, `SystemResponsiveness = 10`, `MMCSS\Tasks\Games` priority (`GPU Priority = 8`, `Priority = 6`), `Win32PrioritySeparation = 0x26`, `NTFS memoryusage = 2` (on ≥12 GB RAM), no 8.3 short names. |
| `$ForceMSI` | `$false` | Forces MSI (Message Signaled Interrupts) mode for GPU, NVMe, USB host controllers, HD Audio (`HDAudBus`), and network adapters to minimize DPC latency. |
| `$DisableNetworkCoalescing` | `$false` | **(Optional)** Disables NIC `*PacketCoalescing` and Wi-Fi `RSC` (Receive Segment Coalescing). Defaults to `$false` (keeping driver defaults lowers CPU load during large downloads and Docker pulls; enable only for an adapter with reproducible latency spikes). |
| `$DisableAudioIdleSleep` | `$false` | **(Optional)** Zeroes `PerformanceIdleTime` on HDA/HDMI audio drivers. Defaults to `$false` (enable only if an audio output pops or clips the start of audio after silence). |
| `$DisableUsbPowerSaving` | `$false` | **(Optional)** Disables USB power saving (`SUB_USB` selective suspend/LPM on AC and `MSPower_DeviceEnable` on S3 hosts). Defaults to `$false` so idle USB hubs do not block deep CPU Package C-states (enable only if a specific USB peripheral disconnects). |
| `$SetWallpaper` | `$null` *(auto: `$true` USB / `$false` `Yaro-Apply`)* | Sets the signature minimalist Yaro wallpaper. Defaults to `$null` (auto: enabled during clean USB installation, disabled in `Yaro-Apply.cmd` so your existing wallpaper is preserved; can be forced to `$true` or `$false`). |

---

## Detailed Optimizations Breakdown

### Removed Bloatware, AI & Telemetry
* Strips 40+ removable UWP packages (`Specialize.ps1` and `FirstLogon.ps1`): Clipchamp, Microsoft News, Weather, Feedback Hub, DevHome, Bing Search, Copilot, Edge GameAssist, Cortana, Solitaire, Office Hub, People, CrossDevice, new Outlook, and consumer promo content, plus removable FODs (QuickAssist, MathRecognizer, `Hello.Face*`, `OneCoreUAP.OneSync`, StepsRecorder, legacy `VBSCRIPT`; permanent OS packages such as `Sense.Client` or `NonRemovable` `CoreAI` on 26H2 are left intact without breaking CBS). Also enables `.NET Framework 3.5` (`NetFx3`) offline on clean setup when `sources\sxs` is present.
* Prevents `UScheduler` / `UScheduler_Oobe` (`DevHomeUpdate`, `CrossDeviceUpdate`, `TFLUpdate`, `OutlookUpdate`) from silently reinstalling apps over the internet, clears Start pins on clean installs, and suppresses Microsoft Account promotional prompts.
* Turns off the advertising ID for all users by policy (`AdvertisingInfo\DisabledByGroupPolicy`) and stops handing the Windows language list to websites and apps (`HttpAcceptLanguageOptOut`).
* Disables user telemetry (`AdvertisingInfo`, `TIPC`, `TailoredExperiences`, `Start_TrackProgs`, `Start_TrackDocs`, `Siuf`), runtime AppCompat / `AppDeviceInventory` tracing and sampling (`AITEnable = 0`, `DisableInstallTracing`, `DisableAPISampling`, `DisableApplicationFootprint`, `DisableInventory`, `DisablePCA`, `DisableUAR`), OneSettings cloud config downloads (`DisableOneSettingsDownloads = 1`, `LimitDiagnosticLogCollection = 1`, `LimitDumpCollection = 1`), Windows Spotlight lock-screen ads (`DisableWindowsSpotlightFeatures`, `RotatingLockScreenEnabled = 0`), Start Menu Recommendations (`HideRecommendedSection`, `HideRecommendedPersonalizedSites`, `HideRecentlyAddedApps`), Share Sheet app promos (`DisableShareAppPromotions`), online Settings tips (`AllowOnlineTips = 0`), cloud font streaming (`EnableFontProviders = 0`), `StorageHealth` ML model downloads (`AllowDiskHealthModelUpdates = 0`), 26H2 `SettingSync` / `EnableWindowsBackup = 0`, cloud clipboard (`AllowCrossDeviceClipboard = 0`), `FindMyDevice`, `whesvc`, `lfsvc` geolocation service, Windows Search geolocation access (`AllowSearchToUseLocation = 0`), `DusmSvc` packet data-usage counter, `CrossDeviceResume` user policies (`IsResumeAllowed = 0`, `IsOneDriveResumeAllowed = 0`), client `WerSvc` / `WerFault.exe` crash hangs (`Disabled = 1`, `DontShowUI = 1`, keeping kernel BSoD minidumps intact), Fault Tolerant Heap (`FTH\Enabled = 0`), and `Flighting` / `CEIP` / `Diagnosis` / `DeviceDirectoryClient` / `input` telemetry tasks.
* Less background work & network hardening: switches Delivery Optimization to official Simple mode (`DODownloadMode = 99`, no P2P and no DO cloud service contact, 1 GB cache cap), disables background Store/MSIX auto-updates and app archiving (`AutoDownload = 2`, `AllowAutomaticAppArchiving = 0`, `DisableBackgroundAutoUpdates = 1`; Store & `winget` still work manually), enforces `FlightSettingsMaxPauseDays = 20000` for Ghost Pause and `AllowOOBEUpdates = 0` / `DisablePrivacyExperience = 1` for clean OOBE, disables LLMNR (`EnableMulticast = 0`), mDNS (`EnableMDNS = 0`), NetBIOS (`DNSClient\EnableNetbios = 0` + `lmhosts = 4` + `EnableLMHOSTS = 0`), ICMP redirects (`EnableICMPRedirect = 0`), `ISATAP` / `6to4` / `Teredo`, WNS cloud push (`NoCloudApplicationNotification = 1`), sets `IKEEXT` (closes idle UDP 500/4500 ports) and `SharedAccess` (keeps WSL2 NAT networking functional at 0 MB idle RAM) to `Manual`, disables dead Game Bar `PresenceWriter` DCOM activation (prevents Event 10010 timeouts), disables unused services (`TermService` / `fDenyTSConnections = 1`, `XboxGipSvc`, `xboxgip`, `GameInputSvc`, `PushToInstall`), and sets Windows Hello / PIN (`PassportForWork\Enabled = 0`) and VBS / Memory Integrity (`DeviceGuard\EnableVirtualizationBasedSecurity = 0`, `HVCI\Enabled = 0`) OFF for lower overhead.

### System Responsiveness, Latency & Explorer UX
* **Native SvcHost Isolation, Memory Compression & Launch Prefetch:** preserves Windows 11's native per-service `svchost` process isolation (no forced `SvcHostSplitThresholdInKB = 0xffffffff` merging) for stronger fault containment on ≥8–16 GB hosts; keeps `SysMain` active for in-RAM **Memory Compression** (`Enable-MMAgent -MemoryCompression`) and standard launch page prefetching (`ApplicationLaunchPrefetching = True`, speeding up browser and IDE cold starts) while disabling background app pre-launching (`ApplicationPreLaunch = False`).
* **`C:\Windows\Temp` permissions & Reserved Storage:** checks/repairs broken `C:\Windows\Temp` permissions (prevents installer errors **2503 / 2502**), disables Windows Reserved Storage (`ShippedWithReserves = 0`), sets AutoRun disabled (`NoDriveTypeAutoRun = 255`), and enables Developer Mode (`AllowDevelopmentWithoutDevLicense = 1`).
* **Certificate Timeout Fix:** eliminates 2-minute hangs during offline/filtered driver and app installations via `ChainEngine` `2500` / `4000` ms CRL/OCSP timeouts while keeping Authenticode revocation checks intact.
* **Explorer & UX:** `MenuShowDelay = 0` ms, keeps standard Windows Explorer process model and startup delay (avoiding extra `explorer.exe` RAM overhead and sign-in contention), disables Explorer Microsoft Graph recent-item/cloud recommendations (`DisableGraphRecentItems = 1`), forced Dark Theme (`AppsUseLightTheme = 0`, `SystemUsesLightTheme = 0`), `TaskbarEndTask`, classic Windows 10 context menu, Explorer opens to "This PC" (`LaunchTo = 1`) with `FolderType = NotSpecified` (no sluggish media folder sniffing; repeated `Yaro-Apply.cmd` runs preserve customized folder views), hides Home & Gallery, shows file extensions (`HideFileExt = 0`), disables Sticky Keys prompt (`506`), disables mouse acceleration (`MouseSpeed = 0`), disables Fast Startup (`HiberbootEnabled = 0`), and enables verbose BSoD crash info.
* **WSL2 & Docker (Developers):** Yaro keeps `SharedAccess = Manual` (WSL2 NAT networking) and intentionally does not overwrite `%USERPROFILE%\.wslconfig`, since modern WSL2 already defaults to `autoMemoryReclaim=dropCache`. On 16 GB RAM hosts after heavy Docker image builds, verify `VmmemWSL` memory reclaim a few minutes after stopping containers and optionally cap `memory=` in `.wslconfig` while factoring in warm-cache rebuild time.

---

## Wallpapers

Yaro includes custom 1920×1080 notebook-paper wallpapers crafted for light and dark desktop themes:

**Light Themes**

<table>
<tr>
<td align="center"><a href="assets/yaro-wallpaper-paper-real.png"><img src="assets/yaro-wallpaper-paper-real.png" width="280" alt="realistic paper"></a><br><sub>realistic paper</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-white.png"><img src="assets/yaro-wallpaper-white.png" width="280" alt="white"></a><br><sub>white</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-cream.png"><img src="assets/yaro-wallpaper-cream.png" width="280" alt="cream"></a><br><sub>cream</sub></td>
</tr>
<tr>
<td align="center"><a href="assets/yaro-wallpaper-yellow.png"><img src="assets/yaro-wallpaper-yellow.png" width="280" alt="yellow"></a><br><sub>yellow</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-grid.png"><img src="assets/yaro-wallpaper-grid.png" width="280" alt="grid"></a><br><sub>grid</sub></td>
<td></td>
</tr>
</table>

**Dark Themes**

<table>
<tr>
<td align="center"><a href="assets/yaro-wallpaper-dark-night.png"><img src="assets/yaro-wallpaper-dark-night.png" width="280" alt="night sky"></a><br><sub>night sky</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-plum.png"><img src="assets/yaro-wallpaper-dark-plum.png" width="280" alt="plum"></a><br><sub>plum</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-ocean.png"><img src="assets/yaro-wallpaper-dark-ocean.png" width="280" alt="ocean"></a><br><sub>ocean</sub></td>
</tr>
<tr>
<td align="center"><a href="assets/yaro-wallpaper-dark-forest.png"><img src="assets/yaro-wallpaper-dark-forest.png" width="280" alt="forest"></a><br><sub>forest</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-cocoa.png"><img src="assets/yaro-wallpaper-dark-cocoa.png" width="280" alt="cocoa"></a><br><sub>cocoa</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-paper-real.png"><img src="assets/yaro-wallpaper-dark-paper-real.png" width="280" alt="black paper"></a><br><sub>black paper</sub></td>
</tr>
<tr>
<td align="center"><a href="assets/yaro-wallpaper-dark-navy.png"><img src="assets/yaro-wallpaper-dark-navy.png" width="280" alt="navy"></a><br><sub>navy</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-graphite.png"><img src="assets/yaro-wallpaper-dark-graphite.png" width="280" alt="graphite"></a><br><sub>graphite</sub></td>
<td align="center"><a href="assets/yaro-wallpaper-dark-grid.png"><img src="assets/yaro-wallpaper-dark-grid.png" width="280" alt="black grid"></a><br><sub>black grid</sub></td>
</tr>
</table>

---

## License & Disclaimer

* Licensed under the [MIT License](LICENSE).
* Not affiliated with or endorsed by Microsoft Corporation. Windows is a registered trademark of Microsoft Corporation.
