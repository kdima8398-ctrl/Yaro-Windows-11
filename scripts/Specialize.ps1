# =============================================================================
#  Yaro - system-wide settings (part 1 of 2)
#  Runs as SYSTEM during Windows Setup (specialize pass), or as Administrator
#  on an already installed Windows via Yaro-Apply.cmd.
#  Log: %SystemRoot%\Setup\Scripts\Yaro\Specialize.log
# =============================================================================
param([switch]$Live, [Security.Principal.SecurityIdentifier]$UserSid)

$ErrorActionPreference = 'Stop'
if ($Live) {
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
  $principal = [Security.Principal.WindowsPrincipal]::new($identity)
  if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    if ($UserSid) { throw 'The system stage requires administrative rights.' }
    $launchPath = $PSCommandPath
    $driveRoot = Split-Path -Qualifier $launchPath
    if ($driveRoot -and $driveRoot -match '^[A-Za-z]:$') {
      $psDrive = Get-PSDrive -Name $driveRoot.Substring(0, 1) -PSProvider FileSystem -ErrorAction SilentlyContinue
      if ($psDrive -and $psDrive.DisplayRoot -and $psDrive.DisplayRoot.StartsWith('\\')) {
        $launchPath = Join-Path $psDrive.DisplayRoot ($launchPath.Substring(2).TrimStart('\'))
      }
    }
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Live -UserSid {1}' -f $launchPath, $identity.User.Value
    $child = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $arguments -Verb RunAs -Wait -PassThru -ErrorAction Stop
    exit $child.ExitCode
  }
  if (-not $UserSid) { $UserSid = $identity.User }
}

. (Join-Path $PSScriptRoot 'YaroCommon.ps1')
if ($null -eq $SetWallpaper) { $SetWallpaper = (-not $Live) }
$ErrorActionPreference = 'Continue'
function Svc([string]$Name, [int]$Start) {
  $subkey = "SYSTEM\CurrentControlSet\Services\$Name"
  if (-not (Test-Path -LiteralPath "HKLM:\$subkey" -ErrorAction SilentlyContinue)) { return }
  if ((Get-ItemProperty -LiteralPath "HKLM:\$subkey" -Name Start -ErrorAction SilentlyContinue).Start -eq $Start) { return }
  try {
    [Microsoft.Win32.Registry]::SetValue("HKEY_LOCAL_MACHINE\$subkey", 'Start', $Start, [Microsoft.Win32.RegistryValueKind]::DWord)
    return
  } catch { $why = $_.Exception.Message }
  # Some service keys are writable only by SYSTEM; the Service Control Manager accepts administrators.
  $mode = @('boot', 'system', 'auto', 'demand', 'disabled')[$Start]
  $out = & sc.exe config $Name start= $mode 2>&1
  if ($LASTEXITCODE -ne 0) { Write-YaroFailure "$Name start=$mode - $why sc.exe: $(($out | Out-String).Trim())" }
}
function Test-YaroOneDriveReportingTask($Task) {
  if ($Task.Path -notlike '\OneDrive Reporting Task-S-1-*') { return $false }
  $actions = @($Task.Definition.Actions)
  if ($actions.Count -ne 1 -or $actions[0].Type -ne 0 -or $actions[0].Arguments -ne '/reporting') { return $false }
  $path = ([string]$actions[0].Path).Trim('"')
  return ($path -like '*\Microsoft\OneDrive\OneDriveStandaloneUpdater.exe' -or
          $path -like '*\Microsoft OneDrive\OneDriveStandaloneUpdater.exe')
}
$LogDir = $YaroLogDir
try {
  New-Item -ItemType Directory -Force -Path $LogDir -ErrorAction Stop | Out-Null
  Start-Transcript -Path (Join-Path $LogDir 'Specialize.log') -Append -ErrorAction Stop | Out-Null
} catch {
  Write-Host "FAIL could not start Specialize.log transcript: $($_.Exception.Message)" -ForegroundColor Red
  throw
}
"Yaro Specialize.ps1 started $(Get-Date)  Live=$Live"

# Clean USB setup only. Keep the Windows identity local and restrict blank passwords to the console.
if (-not $Live) {
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'NoConnectedUser' '1'
  Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\Lsa' 'LimitBlankPasswordUse' '1'
}

if ($Live) {
  try {
    $cpWarn = $null
    Checkpoint-Computer -Description 'Before Yaro' -RestorePointType MODIFY_SETTINGS -WarningVariable cpWarn -WarningAction SilentlyContinue -ErrorAction Stop
    if ($cpWarn) {
      "  restore point skipped ($($cpWarn -join '; '))"
    } else {
      "  restore point created"
    }
  } catch {
    "  WARN restore point not created - $($_.Exception.Message)"
    "  Usually System Protection is off. To turn it on: Win+R > SystemPropertiesProtection >"
    "  drive C: > Configure > Turn on system protection > OK, then run Yaro-Apply.cmd again."
    $answer = Read-Host '  Continue WITHOUT a restore point? [y/N]'
    if ($answer -notmatch '^\s*y(es)?\s*$') {
      "  Stopped. Nothing was changed."
      Stop-Transcript -ErrorAction SilentlyContinue | Out-Null
      exit 1
    }
  }
}

# ---------- 1. Store apps (removed for all users) ----------
"== Apps"
$Apps = Get-YaroRemoveApps
try {
  $provisioned = Get-AppxProvisionedPackage -Online -ErrorAction Stop
} catch { Write-YaroFailure "provisioned app inventory: $($_.Exception.Message)" }
$provisioned | Where-Object { $_.DisplayName -in $Apps } | ForEach-Object {
  "  remove provisioned $($_.DisplayName)"
  $package = $_
  try { Remove-AppxProvisionedPackage -Online -AllUsers -PackageName $package.PackageName -ErrorAction Stop | Out-Null }
  catch { Write-YaroFailure "remove provisioned $($package.DisplayName): $($_.Exception.Message)" }
}
if ($Live) {
  Remove-YaroInstalledApps -AllUsers
  Remove-YaroCoreAI $UserSid.Value
}

# ---------- 2. Windows capabilities (Features on Demand) ----------
"== Capabilities"
$Caps = @('Browser.InternetExplorer*', 'App.StepsRecorder*', 'MathRecognizer*',
          'Media.WindowsMediaPlayer*', 'Language.Handwriting*', 'Language.Speech*', 'Print.Fax.Scan*',
          'OneCoreUAP.OneSync*', '*Wallpaper*', 'App.Support.QuickAssist*', 'VBSCRIPT*')
if ($DisableDefender) { $Caps += 'Microsoft.Windows.Sense.Client*' }
try {
  $capabilities = Get-WindowsCapability -Online -ErrorAction Stop
} catch { Write-YaroFailure "capability inventory: $($_.Exception.Message)" }
$capabilities | Where-Object {
  $name = $_.Name
  $_.State -eq 'Installed' -and $Caps.Where({ $name -like $_ }, 'First').Count -gt 0
} | ForEach-Object {
  "  remove $($_.Name)"
  $capability = $_.Name
  try { Remove-WindowsCapability -Online -Name $capability -ErrorAction Stop | Out-Null }
  catch {
    if (Test-YaroPermanentPackageError $_) { "  NOTE capability $capability is permanent on this Windows build; left as is" }
    else { Write-YaroFailure "remove capability $capability - $($_.Exception.Message)" }
  }
}

# ---------- 3. Optional features ----------
"== Optional features"
$disableFeatures = @('SMB1Protocol', 'MicrosoftWindowsPowerShellV2', 'MicrosoftWindowsPowerShellV2Root',
                     'Printing-XPSServices-Features', 'WorkFolders-Client', 'MSRDC-Infrastructure', 'MediaPlayback')
if ($DisableWindowsAI) { $disableFeatures += 'Recall' }
if ($DisableDefender)  { $disableFeatures += 'Windows-Defender-Default-Definitions' }
if ($DisablePrinting)  { $disableFeatures += 'Printing-Foundation-Features', 'Printing-PrintToPDFServices-Features' }
$features = @{}
try {
  foreach ($feature in (Get-WindowsOptionalFeature -Online -ErrorAction Stop)) {
    $features[$feature.FeatureName] = $feature.State
  }
} catch { Write-YaroFailure "optional feature inventory: $($_.Exception.Message)" }
$enabledFeatures = @($disableFeatures | Where-Object { $features[$_] -eq 'Enabled' })
if ($enabledFeatures.Count -gt 0) {
  "  disable $($enabledFeatures -join ', ')"
  try {
    Disable-WindowsOptionalFeature -Online -FeatureName $enabledFeatures -NoRestart -WarningAction SilentlyContinue -ErrorAction Stop | Out-Null
  } catch {
    foreach ($name in $enabledFeatures) {
      try { Disable-WindowsOptionalFeature -Online -FeatureName $name -NoRestart -WarningAction SilentlyContinue -ErrorAction Stop | Out-Null }
      catch {
        if (Test-YaroPermanentPackageError $_) { "  NOTE feature $name is permanent on this Windows build; left as is" }
        else { Write-YaroFailure "disable feature $name - $($_.Exception.Message)" }
      }
    }
  }
}
# The kernel file carries the servicing build even on releases installed by enablement package.
if ($features['NetFx3'] -in 'Disabled', 'DisabledWithPayloadRemoved') {
  $version = [Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $env:SystemRoot 'System32\ntoskrnl.exe'))
  $baseVersion = '{0}.{1}.{2}' -f $version.FileMajorPart, $version.FileMinorPart, $version.FileBuildPart
  $identity = "Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~$env:PROCESSOR_ARCHITECTURE~~"
  $source = $null
  foreach ($drive in [IO.DriveInfo]::GetDrives()) {
    if ($drive.DriveType -notin 'Fixed', 'Removable', 'CDRom' -or -not $drive.IsReady) { continue }
    $sxs = Join-Path $drive.RootDirectory.FullName 'sources\sxs'
    $cab = Join-Path $sxs "$identity.cab"
    if (-not (Test-Path -LiteralPath $cab -PathType Leaf)) { continue }
    try {
      $package = Get-WindowsPackage -Online -PackagePath $cab -ErrorAction Stop
      if ($package.PackageName -like "$identity$baseVersion.*") { $source = $sxs; break }
      "  skipped incompatible NetFx3 package: $($package.PackageName)"
    } catch { "  WARN cannot verify NetFx3 source $cab - $($_.Exception.Message)" }
  }
  if ($source) {
    "  enable NetFx3 from $source"
    & dism.exe /Online /Enable-Feature /FeatureName:NetFx3 /All /LimitAccess "/Source:$source" /NoRestart *> $null
    if ($LASTEXITCODE -notin 0, 3010) { Write-YaroFailure "enable NetFx3 (DISM exit $LASTEXITCODE)" }
  } else { "  skipped NetFx3 (no matching installation media)" }
}

# ---------- 4. Services ----------
"== Services"
$disableSvcs = [System.Collections.Generic.List[string]]@(
  'DiagTrack', 'dmwappushservice', 'MapsBroker', 'RetailDemo', 'CDPSvc', 'CDPUserSvc',
  'TermService', 'PcaSvc', 'InventorySvc', 'TrkWks', 'DusmSvc', 'WerSvc',
  'whesvc', 'lfsvc', 'PhoneSvc', 'WalletService', 'PushToInstall', 'wuqisvc', 'lmhosts',
  'XblAuthManager', 'XblGameSave', 'XboxNetApiSvc', 'XboxGipSvc', 'GameInputSvc', 'xboxgip'
)
if ($DisableWindowsAI)   { $disableSvcs.Add('WSAIFabricSvc') }
if ($DisablePrinting)    { $disableSvcs.AddRange([string[]]@('Spooler', 'PrintNotify', 'PrintWorkflowUserSvc')) }
if ($DisableBtHandsFree) { $disableSvcs.Add('BTAGService') }
if ($DisableVPN)         { $disableSvcs.AddRange([string[]]@('RasMan', 'RasAuto', 'SstpSvc')) }
if ($RemoveOneDrive)     { $disableSvcs.AddRange([string[]]@('OneSyncSvc', 'CloudBackupRestoreSvc')) }
if ($DisableSearchIndex) { $disableSvcs.Add('WSearch') }
if ($RemoveIntelApp)     { $disableSvcs.Add('igccservice') }
if ($PauseUpdates)       { $disableSvcs.Add('UsoSvc') }
if ($RemoveOneDrive)     { Svc 'CldFlt' 3 }

foreach ($s in $disableSvcs) { Svc $s 4 }
if (-not $PauseUpdates) {
  foreach ($s in 'UsoSvc', 'wuauserv') { Svc $s 3 }
}
foreach ($s in 'RmSvc', 'IKEEXT', 'SharedAccess') { Svc $s 3 }
Svc 'DPS' 2
if ($Live) {
  $stopNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach ($s in $disableSvcs) { [void]$stopNames.Add($s) }
  [void]$stopNames.Add('IKEEXT')
  if ($RemoveOneDrive) { [void]$stopNames.Add('CldFlt') }
  $toStop = [System.Collections.Generic.List[string]]::new()
  try {
    Add-Type -AssemblyName System.ServiceProcess -ErrorAction Stop
    $allCtrls = @([System.ServiceProcess.ServiceController]::GetServices()) + @([System.ServiceProcess.ServiceController]::GetDevices())
    try {
      foreach ($c in $allCtrls) {
        if ($stopNames.Contains($c.ServiceName) -and $c.Status -notin [System.ServiceProcess.ServiceControllerStatus]::Stopped, [System.ServiceProcess.ServiceControllerStatus]::StopPending) {
          $toStop.Add($c.ServiceName)
        }
      }
    } finally {
      foreach ($c in $allCtrls) { $c.Dispose() }
    }
  } catch {
    foreach ($s in $stopNames) { $toStop.Add($s) }
  }
  foreach ($s in $toStop) { & sc.exe stop $s *> $null }
}
# A disabled per-user template still creates a service instance at each sign-in if UserServiceFlags is 3.
foreach ($tmpl in 'CDPUserSvc', 'PrintWorkflowUserSvc', 'OneSyncSvc', 'CloudBackupRestoreSvc') { Clear-YaroUserServiceTemplate $tmpl }
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections' '1'

# ---------- 5. Setup, updates, telemetry, privacy ----------
"== Registry: setup, updates, privacy"
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\BitLocker' 'PreventDeviceEncryption' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\OOBE' 'DisableOOBEUpdate' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\OOBE' 'AllowOOBEUpdates' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\OOBE' 'DisablePrivacyExperience' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE' 'DisableOOBEUpdate' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE' 'HideOOBEUpdate' '1'
$ux = 'HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
if ($PauseUpdates) {
  Set-YaroRegistryValue $ux 'FlightSettingsMaxPauseDays' '20000'
  Set-YaroRegistryValue $ux 'PauseUpdatesExpiryTime' '2077-01-01T00:00:00Z' 'REG_SZ'
  Set-YaroRegistryValue $ux 'PauseFeatureUpdatesStartTime' '2026-01-01T00:00:00Z' 'REG_SZ'
  Set-YaroRegistryValue $ux 'PauseFeatureUpdatesEndTime' '2077-01-01T00:00:00Z' 'REG_SZ'
  Set-YaroRegistryValue $ux 'PauseQualityUpdatesStartTime' '2026-01-01T00:00:00Z' 'REG_SZ'
  Set-YaroRegistryValue $ux 'PauseQualityUpdatesEndTime' '2077-01-01T00:00:00Z' 'REG_SZ'
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoUpdate' '1'
} else {
  foreach ($v in 'FlightSettingsMaxPauseDays', 'PauseUpdatesExpiryTime',
                 'PauseFeatureUpdatesStartTime', 'PauseFeatureUpdatesEndTime',
                 'PauseQualityUpdatesStartTime', 'PauseQualityUpdatesEndTime') {
    Remove-YaroRegistryValue $ux $v
  }
  Remove-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoUpdate'
  Remove-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'AUOptions'
  Remove-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' 'DisableWindowsUpdateAccess'
  Remove-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' 'DoNotConnectToWindowsUpdateInternetLocations'
}
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' 'ExcludeWUDriversInQualityUpdate' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' 'AllowTelemetry' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'DoNotShowFeedbackNotifications' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'DisableOneSettingsDownloads' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'LimitDiagnosticLogCollection' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'LimitDumpCollection' '1'
# Disable AppCompat & AppDeviceInventory runtime tracing/sampling (keeps compat shims engine intact)
$appCompatPol = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\AppCompat'
Set-YaroRegistryValue $appCompatPol 'AITEnable' '0'
foreach ($ac in 'DisableInventory', 'DisablePCA', 'DisableUAR', 'DisableInstallTracing',
                'DisableAPISampling', 'DisableApplicationFootprint',
                'DisableWin32AppBackup', 'DisableApplicationInboxDependencyData') {
  Set-YaroRegistryValue $appCompatPol $ac '1'
}
# Advertising ID off for every user by policy; apps cannot get it and the switch in Settings stays locked
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo' 'DisabledByGroupPolicy' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableActivityFeed' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' 'PublishUserActivities' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' 'UploadUserActivities' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableCdp' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableFontProviders' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' 'AllowCrossDeviceClipboard' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableAppUriHandlers' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableConsumerAccountStateContent' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableCloudOptimizedContent' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsSpotlightFeatures' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableThirdPartySuggestions' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableTailoredExperiencesWithDiagnosticData' '1'
$werPol = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting'
Set-YaroRegistryValue $werPol 'Disabled' '1'
Set-YaroRegistryValue $werPol 'DontShowUI' '1'
Set-YaroRegistryValue $werPol 'DontSendAdditionalData' '1'
Set-YaroRegistryValue $werPol 'LoggingDisabled' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\Windows Error Reporting' 'Disabled' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\Windows Error Reporting' 'DontShowUI' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\PushToInstall' 'DisablePushToInstall' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\MRT' 'DontOfferThroughWUAU' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\MRT' 'DontReportInfectionInformation' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Teams' 'DisableInstallation' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Mail' 'PreventRun' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Chat' 'ChatIcon' '3'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'AllowOnlineTips' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Explorer' 'HideRecommendedSection' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Explorer' 'HideRecommendedPersonalizedSites' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Explorer' 'HideRecentlyAddedApps' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Explorer' 'DisableGraphRecentItems' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\ShareSheet' 'DisableShareAppPromotions' '1'
if (-not $Live) {
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\PolicyManager\current\device\Start' 'ConfigureStartPins' '{"pinnedList": [{}]}' 'REG_SZ'
}
# Prevent Windows Update OOBE orchestrator from silently re-installing bloat apps
foreach ($oobeTask in 'OutlookUpdate', 'DevHomeUpdate', 'CrossDeviceUpdate', 'TFLUpdate') {
  Set-YaroRegistryValue "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Orchestrator\UScheduler\$oobeTask" 'workCompleted' '1'
  foreach ($oobeRoot in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Orchestrator\UScheduler_Oobe', 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\Orchestrator\UScheduler_Oobe') {
    $oobePath = "$oobeRoot\$oobeTask"
    if (Test-Path -LiteralPath $oobePath) { Remove-Item -LiteralPath $oobePath -Recurse -Force -ErrorAction SilentlyContinue }
  }
}
# Delivery Optimization Simple mode (99): direct HTTP only, no P2P and no DO cloud service contact; 1 GB cache cap
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' '99'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DOAbsoluteMaxCacheSize' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\WindowsStore' 'AutoDownload' '2'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Appx' 'AllowAutomaticAppArchiving' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Appx' 'DisableBackgroundAutoUpdates' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'EnableMulticast' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'EnableMDNS' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'EnableNetbios' '0'
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters' 'EnableMDNS' '0'
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Services\NetBT\Parameters' 'EnableLMHOSTS' '0'
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters' 'EnableICMPRedirect' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\TCPIP\v6Transition' 'Teredo_State' 'Disabled' 'REG_SZ'
& netsh.exe int isatap set state disabled *> $null
& netsh.exe int 6to4 set state disabled *> $null
& netsh.exe int teredo set state disabled *> $null
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Connect' 'AllowProjectionToPC' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\LiveCaptions' 'AllowLiveCaptions' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location' 'Value' 'Deny' 'REG_SZ'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Sensor\Overrides\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}' 'SensorPermissionState' '0'
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Services\lfsvc\Service\Configuration' 'Status' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors' 'DisableLocation' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors' 'DisableWindowsLocationProvider' '1'
Set-YaroRegistryValue 'HKLM\SYSTEM\Maps' 'AutoUpdateEnabled' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Maps' 'AutoDownloadAndUpdateMapData' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Maps' 'AllowUntriggeredNetworkTrafficOnSettingsPage' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds' 'EnableFeeds' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\FindMyDevice' 'AllowFindMyDevice' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\StorageHealth' 'AllowDiskHealthModelUpdates' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\SettingSync' 'DisableSettingSync' '2'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\SettingSync' 'DisableSettingSyncUserOverride' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\SettingSync' 'EnableWindowsBackup' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\PreviewBuilds' 'AllowBuildPreview' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Messaging' 'AllowMessageSync' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\CurrentVersion\Software Protection Platform' 'NoGenTicket' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\PushNotifications' 'NoCloudApplicationNotification' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' '0'
if ($DisableWindowsAI) {
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' '1'
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\WindowsNotepad' 'DisableAIFeatures' '1'
  foreach ($aiPol in 'DisableAIDataAnalysis', 'DisableClickToDo', 'DisableSettingsAgent', 'DisableAgentConnectors', 'DisableAgentWorkspaces') {
    Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' $aiPol '1'
  }
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'AllowRecallEnablement' '0'
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'TurnOffSavingSnapshots' '1'
  $paintPol = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'
  foreach ($val in 'DisableCocreator', 'DisableImageCreator', 'DisableGenerativeFill') {
    Set-YaroRegistryValue $paintPol $val '1'
  }
}
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\StorageSense' 'AllowStorageSenseGlobal' '0'
$oneDrivePolicy = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\OneDrive'
Set-YaroRegistryValue $oneDrivePolicy 'DisableFileSyncNGSC' '1'
if ($RemoveOneDrive) {
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\OneDrive' 'PreventNetworkTrafficPreUserSignIn' '1'
}
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\WindowsInkWorkspace' 'AllowWindowsInkWorkspace' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'NoDriveTypeAutoRun' '255'
if ($DisableBgApps) {
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground' '2'
}
if ($DebloatEdge) {
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\EdgeUpdate' 'CreateDesktopShortcutDefault' '0'
  $edgePol = 'HKLM\SOFTWARE\Policies\Microsoft\Edge'
  Set-YaroRegistryValue $edgePol 'StartupBoostEnabled' '0'
  Set-YaroRegistryValue $edgePol 'BackgroundModeEnabled' '0'
  Set-YaroRegistryValue $edgePol 'HubsSidebarEnabled' '0'
  Set-YaroRegistryValue $edgePol 'PersonalizationReportingEnabled' '0'
  Set-YaroRegistryValue $edgePol 'ShowRecommendationsEnabled' '0'
  Set-YaroRegistryValue $edgePol 'HideFirstRunExperience' '1'
  Set-YaroRegistryValue $edgePol 'UserFeedbackAllowed' '0'
  Set-YaroRegistryValue $edgePol 'ConfigureDoNotTrack' '1'
  Set-YaroRegistryValue $edgePol 'AlternateErrorPagesEnabled' '0'
  Set-YaroRegistryValue $edgePol 'EdgeCollectionsEnabled' '0'
  Set-YaroRegistryValue $edgePol 'EdgeShoppingAssistantEnabled' '0'
  Set-YaroRegistryValue $edgePol 'MicrosoftEdgeInsiderPromotionEnabled' '0'
  Set-YaroRegistryValue $edgePol 'ShowMicrosoftRewards' '0'
  Set-YaroRegistryValue $edgePol 'WebWidgetAllowed' '0'
  Set-YaroRegistryValue $edgePol 'DiagnosticData' '0'
  Set-YaroRegistryValue $edgePol 'EdgeAssetDeliveryServiceEnabled' '0'
  Set-YaroRegistryValue $edgePol 'WalletDonationEnabled' '0'
  Set-YaroRegistryValue $edgePol 'DefaultBrowserSettingsCampaignEnabled' '0'
  foreach ($ep in 'BuiltInDnsClientEnabled', 'MetricsReportingEnabled', 'SendSiteInfoToImproveServices',
                  'CopilotPageContext', 'CopilotCDPPageContext', 'EdgeEntraCopilotPageContext',
                  'ComposeInlineEnabled', 'NewTabPageContentEnabled', 'SpotlightExperiencesAndRecommendationsEnabled',
                  'PromotionalTabsEnabled', 'SearchbarAllowed', 'EdgeWorkspacesEnabled', 'EdgeFollowEnabled',
                  'CryptoWalletEnabled', 'GameAssistEnabled', 'EdgeGameAssistEnabled') {
    Set-YaroRegistryValue $edgePol $ep '0'
  }
  Set-YaroRegistryValue $edgePol 'GenAILocalFoundationalModelSettings' '1'
  Set-YaroRegistryValue "$edgePol\ExtensionInstallBlocklist" '1' 'ofefcgjbeghpigppfmkologfjadafddi' 'REG_SZ'
}
if ($EnablePhotoViewer) {
  $pvKey = 'HKLM\SOFTWARE\Microsoft\Windows Photo Viewer\Capabilities\FileAssociations'
  foreach ($ext in '.bmp', '.dib', '.gif', '.ico', '.jfif', '.jpe', '.jpeg', '.jpg', '.jxr', '.png', '.tif', '.tiff', '.wdp') {
    Set-YaroRegistryValue $pvKey $ext 'PhotoViewer.FileAssoc.Tiff' 'REG_SZ'
  }
}

# ---------- 6. Search (no web results, no WebView2 in Search) ----------
"== Registry: search"
$fm = 'HKLM\SYSTEM\CurrentControlSet\Control\FeatureManagement\Overrides\8\1694661260'
Set-YaroRegistryValue $fm 'EnabledState' '1'; Set-YaroRegistryValue $fm 'EnabledStateOptions' '0'; Set-YaroRegistryValue $fm 'Variant' '0'
Set-YaroRegistryValue $fm 'VariantPayload' '0'; Set-YaroRegistryValue $fm 'VariantPayloadKind' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'EnableDynamicContentInWSB' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'DisableWebSearch' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'ConnectedSearchUseWeb' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'AllowCloudSearch' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'AllowSearchToUseLocation' '0'

# ---------- 7. Fast installers and drivers (no 2-minute CRL hangs) ----------
"== Registry: installers and drivers"
foreach ($k in 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WinTrust\Trust Providers\Software Publishing',
               'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\WinTrust\Trust Providers\Software Publishing') {
  $mState = [Microsoft.Win32.Registry]::GetValue((Get-YaroRegistryPath $k), 'State', $null)
  if ($mState -is [int] -and ($mState -in 0x00023c00, 0x00023e00)) {
    Remove-YaroRegistryValue $k 'State'
  }
}
# WinTrust bit 0x200 (WTPF_IGNOREREVOKATION): clear it so publisher certificate revocation check stays enabled (0x23c00).
$wtDef = 'HKU\.DEFAULT\Software\Microsoft\Windows\CurrentVersion\WinTrust\Trust Providers\Software Publishing'
$wtDefVal = [Microsoft.Win32.Registry]::GetValue((Get-YaroRegistryPath $wtDef), 'State', $null)
if ($wtDefVal -is [int] -and (($wtDefVal -band 0x200) -ne 0)) {
  Set-YaroRegistryValue $wtDef 'State' ('0x{0:x8}' -f ($wtDefVal -band (-bnot 0x200))) 'REG_DWORD'
}
foreach ($k in 'HKLM\SOFTWARE\Microsoft\Cryptography\OID\EncodingType 0\CertDllCreateCertificateChainEngine\Config',
               'HKLM\SOFTWARE\WOW6432Node\Microsoft\Cryptography\OID\EncodingType 0\CertDllCreateCertificateChainEngine\Config',
               'HKLM\SOFTWARE\Policies\Microsoft\SystemCertificates\ChainEngine\Config',
               'HKLM\SOFTWARE\WOW6432Node\Policies\Microsoft\SystemCertificates\ChainEngine\Config') {
  Set-YaroRegistryValue $k 'ChainUrlRetrievalTimeoutMilliseconds' '2500'
  Set-YaroRegistryValue $k 'ChainRevAccumulativeUrlRetrievalTimeoutMilliseconds' '4000'
}
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Installer' 'LimitSystemRestoreCheckpointing' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DriverSearching' 'DontSearchWindowsUpdate' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DriverSearching' 'SearchOrderConfig' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching' 'SearchOrderConfig' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Device Metadata' 'PreventDeviceMetadataFromNetwork' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Device Metadata' 'PreventDeviceMetadataFromNetwork' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DeviceInstall\Settings' 'DisableSendGenericDriverNotFoundToWER' '1'
if ($DisableSmartScreen) {
  Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\CI\Policy' 'VerifiedAndReputablePolicyState' '0'
}

# ---------- 8. Performance, memory, file system ----------
"== Registry: performance"
# Preserve Windows native svchost per-service isolation (do not force SvcHostSplitThresholdInKB = 0xffffffff).
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control' 'WaitToKillServiceTimeout' '5000' 'REG_SZ'
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager' 'DisableWpbtExecution' '1'
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' '0'
if ([Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management', 'DisablePagingExecutive', 0) -eq 1) {
  Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' 'DisablePagingExecutive' '0'
}
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\CrashControl' 'DisplayParameters' '1'
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\CrashControl' 'DisableEmoticon' '1'
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard' 'EnableVirtualizationBasedSecurity' '0'
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled' '0'
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' '2'
Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\ReserveManager' 'ShippedWithReserves' '0'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' 'AllowDevelopmentWithoutDevLicense' '1'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'NetworkThrottlingIndex' '0xffffffff'
Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\FTH' 'Enabled' '0'
if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\FTH\State') {
  Remove-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\FTH\State' -Recurse -Force -ErrorAction SilentlyContinue
  New-Item -Path 'HKLM:\SOFTWARE\Microsoft\FTH\State' -Force -ErrorAction SilentlyContinue | Out-Null
}
if ($PreferIPv4) {
  $tcpip6Key = 'HKLM\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters'
  $curComp = [Microsoft.Win32.Registry]::GetValue("HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters", 'DisabledComponents', 0)
  $newComp = if ($curComp -is [int]) { $curComp -bor 32 } else { 32 }
  Set-YaroRegistryValue $tcpip6Key 'DisabledComponents' ([string]$newComp)
}
if ($DisableHibernation) {
  Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HibernateEnabled' '0'
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FlyoutMenuSettings' 'ShowHibernateOption' '0'
  & powercfg.exe /hibernate off *> $null
}
& fsutil.exe behavior set disablelastaccess 1 *> $null
if ($LASTEXITCODE -ne 0) { Write-YaroFailure "set NTFS last-access behavior (exit $LASTEXITCODE)" }
$ramGb = try { [math]::Round((Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory / 1GB) } catch { 0 }
if ($ramGb -ge 12) { & fsutil.exe behavior set memoryusage 2 *> $null }
& dism.exe /Online /Set-ReservedStorageState /State:Disabled *> $null
if ($LASTEXITCODE -notin 0, 3010) { Write-YaroFailure "disable reserved storage (DISM exit $LASTEXITCODE)" }
[Environment]::SetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT', '1', 'Machine')
[Environment]::SetEnvironmentVariable('DOTNET_CLI_TELEMETRY_OPTOUT', '1', 'Machine')
if ($ArgonPerformance) {
  "== Argon performance"
  # Power throttling only slows BACKGROUND apps (never the active game). Keeping it on leaves more
  # turbo/thermal headroom for the game and lets 12-14th gen Intel move background work to E-cores.
  # Earlier Yaro versions turned it off, so the old value is removed.
  Remove-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' 'PowerThrottlingOff'
  # MMCSS reserve for background tasks: Windows treats values below 10 (including 0) as 20, so 10 is the lowest effective value.
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'SystemResponsiveness' '10'
  $mmcssGames = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'
  Set-YaroRegistryValue $mmcssGames 'GPU Priority' '8'
  Set-YaroRegistryValue $mmcssGames 'Priority' '6'
  Set-YaroRegistryValue $mmcssGames 'Scheduling Category' 'High' 'REG_SZ'
  Set-YaroRegistryValue $mmcssGames 'SFIO Priority' 'High' 'REG_SZ'
  # Short, variable CPU quantums with high foreground priority boost (0x26)
  Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' '0x26'
  Set-YaroRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel' 'GlobalTimerResolutionRequests' '1'
  $nicKeywords = [System.Collections.Generic.List[string]]@('*WakeOnMagicPacket', '*WakeOnPattern')
  if ($DisableNetworkCoalescing) { $nicKeywords.Add('*PacketCoalescing') }
  Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue |
    Where-Object { $_.PSChildName -match '^\d{4}$' } |
    ForEach-Object {
      $nicProps = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue
      if (-not $nicProps) { return }
      $nicKey = "HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}\$($_.PSChildName)"
      foreach ($kw in $nicKeywords) {
        if ($null -ne $nicProps.$kw -and [string]$nicProps.$kw -ne '0') {
          Set-YaroRegistryValue $nicKey $kw '0' 'REG_SZ'
        }
      }
    }
  # Audio: optionally prevent HDMI/DP/HDA idle sleep pops by zeroing PerformanceIdleTime (opt-in)
  if ($DisableAudioIdleSleep) {
    Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e96c-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue |
      Where-Object { $_.PSChildName -match '^\d{4}$' } |
      ForEach-Object {
        $pwrPath = Join-Path $_.PSPath 'PowerSettings'
        if (Test-Path -LiteralPath $pwrPath -ErrorAction SilentlyContinue) {
          $psProps = Get-ItemProperty -LiteralPath $pwrPath -Name 'PerformanceIdleTime' -ErrorAction SilentlyContinue
          if ($psProps -and $null -ne $psProps.PerformanceIdleTime) {
            try {
              [Microsoft.Win32.Registry]::SetValue("HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Class\{4d36e96c-e325-11ce-bfc1-08002be10318}\$($_.PSChildName)\PowerSettings", 'PerformanceIdleTime', [byte[]]@(0,0,0,0), [Microsoft.Win32.RegistryValueKind]::Binary)
            } catch { }
          }
        }
      }
  }
  # USB: optionally disable device-level power saving on S3/desktop hosts (opt-in; keep default for CPU Package C-states)
  if ($DisableUsbPowerSaving -and -not (Test-YaroModernStandby)) {
    try {
      Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSPower_DeviceEnable' -ErrorAction Stop |
        Where-Object { $_.InstanceName -like 'USB*' -and $_.Enable -eq $true } |
        ForEach-Object {
          try { Set-CimInstance -InputObject $_ -Property @{ Enable = $false } -ErrorAction Stop } catch { }
        }
    } catch { }
  }
  # Disable unused kernel ETW AutoLoggers (reduces NonPaged Pool and background tracing overhead).
  # Keep DiagLog and WdiContextLog active: DPS (Diagnostic Policy Service) and SRUM (Taskmgr) depend on them.
  foreach ($reqLg in 'DiagLog', 'WdiContextLog') {
    if ([Microsoft.Win32.Registry]::GetValue("HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\WMI\Autologger\$reqLg", 'Start', $null) -eq 0) {
      Set-YaroRegistryValue "HKLM\SYSTEM\CurrentControlSet\Control\WMI\Autologger\$reqLg" 'Start' '1'
    }
  }
  $offLoggers = [System.Collections.Generic.List[string]]@(
    'Diagtrack-Listener', 'Microsoft-Windows-Rdp-Graphics-RdpIdd-Trace'
  )
  if ($DisablePrinting) { $offLoggers.Add('SpoolerLogger') }
  if ($DisableDefender) { $offLoggers.AddRange([string[]]@('DefenderApiLogger', 'DefenderAuditLogger')) }
  foreach ($lg in $offLoggers) {
    if (Test-Path -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\$lg" -ErrorAction SilentlyContinue) {
      Set-YaroRegistryValue "HKLM\SYSTEM\CurrentControlSet\Control\WMI\Autologger\$lg" 'Start' '0'
      if ($Live) { & logman.exe stop $lg -ets *> $null }
    }
  }
  # Wi-Fi: optionally disable RSC (Receive Segment Coalescing) only when requested (driver default lowers CPU load)
  if ($DisableNetworkCoalescing) {
    try {
      Get-NetAdapter -ErrorAction Stop | Where-Object { $_.NdisPhysicalMedium -eq 9 } | ForEach-Object {
        Disable-NetAdapterRsc -Name $_.Name -IPv4 -IPv6 -ErrorAction SilentlyContinue
      }
    } catch { }
  }
  & fsutil.exe 8dot3name set 1 *> $null
  if ($LASTEXITCODE -ne 0) { Write-YaroFailure "turn off 8.3 short names (exit $LASTEXITCODE)" }
}
if ($ForceMSI) {
  "== MSI mode for GPU, NVMe, USB, HD Audio and network adapters"
  try {
    Get-PnpDevice -PresentOnly -ErrorAction Stop |
      Where-Object { ($_.Class -in 'Display', 'SCSIAdapter', 'Net', 'USB' -or $_.Service -eq 'HDAudBus') -and $_.InstanceId -like 'PCI\*' } |
      ForEach-Object {
        $msi = "SYSTEM\CurrentControlSet\Enum\$($_.InstanceId)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
        if (Test-Path -LiteralPath "HKLM:\$msi" -ErrorAction SilentlyContinue) {
          Set-YaroRegistryValue "HKLM\$msi" 'MSISupported' '1'
          "  MSI on: $($_.FriendlyName)"
        }
      }
  } catch { Write-YaroFailure "MSI mode: $($_.Exception.Message)" }
}

# ---------- 9. Explorer: "Open in Notepad" for every file ----------
try {
  $notepad = Join-Path $env:SystemRoot 'System32\notepad.exe'
  $k = [Microsoft.Win32.Registry]::LocalMachine.CreateSubKey('SOFTWARE\Classes\*\shell\YaroOpenInNotepad')
  $k.SetValue('', 'Open in Notepad'); $k.SetValue('Icon', $notepad)
  $c = $k.CreateSubKey('command'); $c.SetValue('', ('"{0}" "%1"' -f $notepad)); $c.Close(); $k.Close()
} catch { Write-YaroFailure "Open in Notepad: $($_.Exception.Message)" }

# ---------- Windows Temp permissions (installers fail with errors 2503/2502 when broken) ----------
"== Windows Temp permissions"
Repair-YaroWindowsTemp

# Disable Xbox Game Bar PresenceWriter DCOM activation (stops Event ID 10010 30s timeouts after removing Game Bar)
$pwSubkey = 'SOFTWARE\Microsoft\WindowsRuntime\ActivatableClassId\Windows.Gaming.GameBar.PresenceServer.Internal.PresenceWriter'
if (Test-Path -LiteralPath "HKLM:\$pwSubkey" -ErrorAction SilentlyContinue) {
  if ((Get-ItemProperty -LiteralPath "HKLM:\$pwSubkey" -Name 'ActivationType' -ErrorAction SilentlyContinue).ActivationType -ne 0) {
    try {
      if (-not ('YaroPriv' -as [type])) {
        Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class YaroPriv{[DllImport("advapi32.dll")]public static extern bool OpenProcessToken(IntPtr h,uint a,out IntPtr t);[DllImport("advapi32.dll",CharSet=CharSet.Unicode)]public static extern bool LookupPrivilegeValue(string s,string n,out L l);[DllImport("advapi32.dll")]public static extern bool AdjustTokenPrivileges(IntPtr t,bool d,ref T tp,uint l,IntPtr p,IntPtr r);public struct L{public uint a;public int b;}public struct T{public uint c;public L l;public uint a;}public static void E(string n){IntPtr h;if(OpenProcessToken(System.Diagnostics.Process.GetCurrentProcess().Handle,0x28,out h)){T t=new T{c=1,a=2};if(LookupPrivilegeValue(null,n,out t.l))AdjustTokenPrivileges(h,false,ref t,0,IntPtr.Zero,IntPtr.Zero);}}}' -ErrorAction SilentlyContinue
      }
      [YaroPriv]::E('SeTakeOwnershipPrivilege')
      [YaroPriv]::E('SeRestorePrivilege')
      $admSid = [System.Security.Principal.SecurityIdentifier]'S-1-5-32-544'
      $admRule = New-Object System.Security.AccessControl.RegistryAccessRule($admSid, [System.Security.AccessControl.RegistryRights]::FullControl, ([System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit), [System.Security.AccessControl.PropagationFlags]::None, [System.Security.AccessControl.AccessControlType]::Allow)
      $kOwn = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($pwSubkey, 'ReadWriteSubTree', 'TakeOwnership')
      if ($kOwn) { $o = $kOwn.GetAccessControl('Owner'); $o.SetOwner($admSid); $kOwn.SetAccessControl($o); $kOwn.Close() }
      $kPerm = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($pwSubkey, 'ReadWriteSubTree', 'ReadPermissions,ChangePermissions')
      if ($kPerm) { $p = $kPerm.GetAccessControl('Access'); $p.SetAccessRule($admRule); $kPerm.SetAccessControl($p); $kPerm.Close() }
      [Microsoft.Win32.Registry]::SetValue("HKEY_LOCAL_MACHINE\$pwSubkey", 'ActivationType', 0, [Microsoft.Win32.RegistryValueKind]::DWord)
    } catch { }
  }
}

# ---------- 10. Security options ----------
"== Security options"
if ($SilentUAC) { Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'ConsentPromptBehaviorAdmin' '0' }
if ($DisableSmartScreen) {
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableSmartScreen' '0'
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' 'SmartScreenEnabled' 'Off' 'REG_SZ'
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppHost' 'EnableWebContentEvaluation' '0'
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Attachments' 'ScanWithAntiVirus' '1'
  if ($DebloatEdge -or $DisableSmartScreen) {
    Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Edge' 'SmartScreenEnabled' '0'
    Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Edge' 'SmartScreenPuaEnabled' '0'
  }
  if ($Live) { Get-Process -Name 'smartscreen' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue }
}
if ($DisableDefender) {
  $d = 'HKLM\SOFTWARE\Policies\Microsoft\Windows Defender'
  Set-YaroRegistryValue $d 'DisableAntiSpyware' '1'
  Set-YaroRegistryValue $d 'DisableAntiVirus' '1'
  Set-YaroRegistryValue "$d\Real-Time Protection" 'DisableRealtimeMonitoring' '1'
  Set-YaroRegistryValue "$d\Real-Time Protection" 'DisableBehaviorMonitoring' '1'
  Set-YaroRegistryValue "$d\Real-Time Protection" 'DisableOnAccessProtection' '1'
  Set-YaroRegistryValue "$d\Real-Time Protection" 'DisableScanOnRealtimeEnable' '1'
  Set-YaroRegistryValue "$d\Real-Time Protection" 'DisableIOAVProtection' '1'
  Set-YaroRegistryValue "$d\Spynet" 'SpynetReporting' '0'
  Set-YaroRegistryValue "$d\Spynet" 'SubmitSamplesConsent' '2'
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Systray' 'HideSystray' '1'
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Notifications' 'DisableNotifications' '1'
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Notifications' 'DisableEnhancedNotifications' '1'
  Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'HideSCAHealth' '1'
  if (-not ('YaroPriv' -as [type])) {
    Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class YaroPriv{[DllImport("advapi32.dll")]public static extern bool OpenProcessToken(IntPtr h,uint a,out IntPtr t);[DllImport("advapi32.dll",CharSet=CharSet.Unicode)]public static extern bool LookupPrivilegeValue(string s,string n,out L l);[DllImport("advapi32.dll")]public static extern bool AdjustTokenPrivileges(IntPtr t,bool d,ref T tp,uint l,IntPtr p,IntPtr r);public struct L{public uint a;public int b;}public struct T{public uint c;public L l;public uint a;}public static void E(string n){IntPtr h;if(OpenProcessToken(System.Diagnostics.Process.GetCurrentProcess().Handle,0x28,out h)){T t=new T{c=1,a=2};if(LookupPrivilegeValue(null,n,out t.l))AdjustTokenPrivileges(h,false,ref t,0,IntPtr.Zero,IntPtr.Zero);}}}' -ErrorAction SilentlyContinue
  }
  [YaroPriv]::E('SeTakeOwnershipPrivilege')
  [YaroPriv]::E('SeRestorePrivilege')
  # While Defender runs, Windows locks its services (even for SYSTEM during setup).
  $locked = @()
  # The Security tray icon is useless while Defender is off
  Remove-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' 'SecurityHealth'
  $adminSid = [System.Security.Principal.SecurityIdentifier]'S-1-5-32-544'
  $fullRule = New-Object System.Security.AccessControl.RegistryAccessRule($adminSid, [System.Security.AccessControl.RegistryRights]::FullControl, ([System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit), [System.Security.AccessControl.PropagationFlags]::None, [System.Security.AccessControl.AccessControlType]::Allow)
  foreach ($s in 'WinDefend', 'WdNisSvc', 'Sense', 'MDCoreSvc', 'webthreatdefsvc', 'webthreatdefusersvc', 'wscsvc', 'SecurityHealthService', 'WdFilter', 'WdBoot', 'WdNisDrv') {
    $subkey = "SYSTEM\CurrentControlSet\Services\$s"
    if (-not (Test-Path -LiteralPath "HKLM:\$subkey" -ErrorAction SilentlyContinue)) { continue }
    if ((Get-ItemProperty -LiteralPath "HKLM:\$subkey" -Name Start -ErrorAction SilentlyContinue).Start -eq 4) { continue }
    try {
      [Microsoft.Win32.Registry]::SetValue("HKEY_LOCAL_MACHINE\$subkey", 'Start', 4, [Microsoft.Win32.RegistryValueKind]::DWord)
    } catch {
      $unlocked = $false
      if ($Live) {
        try {
          $k1 = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($subkey, 'ReadWriteSubTree', 'TakeOwnership')
          if ($k1) { $o = $k1.GetAccessControl('Owner'); $o.SetOwner($adminSid); $k1.SetAccessControl($o); $k1.Close() }
          $k2 = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($subkey, 'ReadWriteSubTree', 'ReadPermissions,ChangePermissions')
          if ($k2) { $p = $k2.GetAccessControl('Access'); $p.SetAccessRule($fullRule); $k2.SetAccessControl($p); $k2.Close() }
          [Microsoft.Win32.Registry]::SetValue("HKEY_LOCAL_MACHINE\$subkey", 'Start', 4, [Microsoft.Win32.RegistryValueKind]::DWord)
          & sc.exe stop $s *> $null
          $unlocked = $true
        } catch { }
      }
      if (-not $unlocked) { $locked += $s }
    }
  }
  Clear-YaroUserServiceTemplate 'webthreatdefusersvc'
  # Suppress recurring "Windows Security Center service can't be started" (wscui.cpl) popups whenever wscsvc is disabled.
  if ((Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\wscsvc' -Name Start -ErrorAction SilentlyContinue).Start -eq 4) {
    foreach ($wscSub in 'SOFTWARE\Microsoft\Security Center', 'SOFTWARE\Microsoft\Windows\CurrentVersion\Security and Maintenance\Providers\COM\{E8433B72-5842-4d43-8645-BC2C35960837}') {
      if (Test-Path -LiteralPath "HKLM:\$wscSub" -ErrorAction SilentlyContinue) {
        try {
          $k1 = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($wscSub, 'ReadWriteSubTree', 'TakeOwnership')
          if ($k1) { $o = $k1.GetAccessControl('Owner'); $o.SetOwner($adminSid); $k1.SetAccessControl($o); $k1.Close() }
          $k2 = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($wscSub, 'ReadWriteSubTree', 'ReadPermissions,ChangePermissions')
          if ($k2) { $p = $k2.GetAccessControl('Access'); $p.SetAccessRule($fullRule); $k2.SetAccessControl($p); $k2.Close() }
        } catch { }
      }
    }
    Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Security and Maintenance\Providers\COM\{E8433B72-5842-4d43-8645-BC2C35960837}' 'Disabled' '1'
    foreach ($scFlag in 'cval', 'FirstRunDisabled', 'AntiVirusDisableNotify', 'FirewallDisableNotify', 'UacDisableNotify', 'AutoUpdateDisableNotify', 'InternetSettingsDisableNotify') {
      Set-YaroRegistryValue 'HKLM\SOFTWARE\Microsoft\Security Center' $scFlag '1'
    }
    $wscCpl = Join-Path $env:SystemRoot 'System32\wscui.cpl'
    if (Test-Path -LiteralPath $wscCpl -PathType Leaf) {
      & takeown.exe /F $wscCpl /A *> $null
      & icacls.exe $wscCpl /remove:d '*S-1-1-0' /C *> $null
      & icacls.exe $wscCpl /grant '*S-1-5-32-544:(F)' /C *> $null
      & icacls.exe $wscCpl /deny '*S-1-1-0:(X)' /C *> $null
    }
  }
  if ($locked) { "  NOTE Windows protects the Defender services ($($locked -join ', ')); they stay as they are" }
  # With Tamper Protection on, Defender ignores the policies above.
  $tamper = $null
  try { $tamper = (Get-MpComputerStatus -ErrorAction Stop).IsTamperProtected } catch { }
  if ($tamper -eq $true) {
    $how = 'Tamper Protection is on, so Defender ignores these settings. Turn it off (Windows Security > Virus & threat protection > Manage settings), then run Yaro-Apply.cmd again'
    if ($Live) { Write-YaroFailure "Defender stays on: $how" } else { "  NOTE Defender stays on: $how" }
  }
}

# ---------- 11. Intel telemetry (only if Intel software installed it) ----------
"== Intel telemetry cleanup"
$intelProduct = '{420234D0-4C97-4B9F-B997-EC2AFDC5C695}'
try {
  $installer = New-Object -ComObject WindowsInstaller.Installer -ErrorAction Stop
  if ($installer.ProductState($intelProduct) -in 1, 5) {
    $result = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') -ArgumentList "/x $intelProduct /qn /norestart" -Wait -PassThru -WindowStyle Hidden -ErrorAction Stop
    if ($result.ExitCode -notin 0, 1605, 1614, 3010) { Write-YaroFailure "uninstall Intel telemetry (MSI exit $($result.ExitCode))" }
  }
} catch { Write-YaroFailure "Intel telemetry MSI: $($_.Exception.Message)" }
foreach ($s in 'ESRV_SVC_QUEENCREEK', 'USER_ESRV_SVC_QUEENCREEK', 'SystemUsageReportSvc_QUEENCREEK', 'Intel(R) SUR QC SAM', 'semav6msr64') {
  if (Test-Path -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$s" -ErrorAction SilentlyContinue) {
    & sc.exe stop $s *> $null
    & sc.exe delete $s *> $null
    if ($LASTEXITCODE -notin 0, 1072) { Write-YaroFailure "delete Intel telemetry service $s (exit $LASTEXITCODE)" }
  }
}
foreach ($s in 'IntelTelemetryAgent', 'IntelCollectorService') { Svc $s 4 }
Svc 'PresentMonSharedService' 3
# Service of the old "Intel HD Graphics Control Panel" app, which Yaro removes (AppUp.IntelGraphicsControlPanel).
# Manual = it no longer runs all the time but can still start if that panel is installed again.
Svc 'igfxCUIService2.0.0.0' 3

# ---------- 12. Background scheduled tasks ----------
"== Scheduled tasks"
try {
  $scheduler = New-Object -ComObject Schedule.Service -ErrorAction Stop
  $scheduler.Connect()
  $folder = $scheduler.GetFolder('\')
  $taskPaths = '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser',
             '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser Exp',
             '\Microsoft\Windows\Application Experience\MareBackup',
             '\Microsoft\Windows\Application Experience\PcaPatchDbTask',
             '\Microsoft\Windows\Application Experience\StartupAppTask',
             '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator',
             '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
             '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector',
             '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticResolver',
             '\Microsoft\Windows\Maintenance\WinSAT',
             '\Microsoft\Windows\Flighting\FeatureConfig\UsageDataReporting',
             '\Microsoft\Windows\Flighting\FeatureConfig\UsageDataFlushing',
             '\Microsoft\Windows\Flighting\FeatureConfig\UsageDataReceiver',
             '\Microsoft\Windows\Flighting\FeatureConfig\GovernedFeatureUsageProcessing',
             '\Microsoft\Windows\Flighting\FeatureConfig\ReconcileConfigs',
             '\Microsoft\Windows\Flighting\FeatureConfig\ReconcileFeatures',
             '\Microsoft\Windows\Flighting\FeatureConfig\SafeguardsReconciliation',
             '\Microsoft\Windows\Flighting\OneSettings\RefreshCache',
             '\Microsoft\Windows\Feedback\Siuf\DmClient',
             '\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload',
             '\Microsoft\Windows\Windows Error Reporting\QueueReporting',
             '\Microsoft\Windows\Diagnosis\RecommendedTroubleshootingScanner',
             '\Microsoft\Windows\Diagnosis\Scheduled',
             '\Microsoft\Windows\Diagnosis\UnexpectedCodepath',
             '\Microsoft\Windows\Shell\FamilySafetyMonitor',
             '\Microsoft\Windows\Shell\FamilySafetyRefreshTask',
             '\Microsoft\Windows\Shell\ThemesSyncedImageDownload',
             '\Microsoft\Windows\Maps\MapsToastTask',
             '\Microsoft\Windows\Maps\MapsUpdateTask',
             '\Microsoft\Windows\RetailDemo\CleanupOfflineContent',
             '\Microsoft\Windows\Autochk\Proxy',
             '\Microsoft\Windows\Chkdsk\ProactiveScan',
             '\Microsoft\Windows\ApplicationData\appuriverifierdaily',
             '\Microsoft\Windows\ApplicationData\appuriverifierinstall',
             '\Microsoft\Windows\DUSM\dusmtask',
             '\Microsoft\Windows\InstallService\ScanForUpdates',
             '\Microsoft\Windows\InstallService\ScanForUpdatesAsUser',
             '\Microsoft\Windows\InstallService\WakeUpAndContinueUpdates',
             '\Microsoft\Windows\InstallService\WakeUpAndScanForUpdates',
             '\Microsoft\Windows\WwanSvc\NotificationTask',
             '\Microsoft\Windows\WwanSvc\OobeDiscovery',
             '\Microsoft\Windows\Management\Provisioning\Cellular',
             '\Microsoft\Windows\Device Information\Device',
             '\Microsoft\Windows\Device Information\Device User',
             '\Microsoft\Windows\Sustainability\SustainabilityTelemetry',
             '\Microsoft\Windows\Sustainability\PowerGridForecastTask',
             '\Microsoft\Windows\PerformanceTrace\ShowFeedbackToast',
             '\Microsoft\Windows\PerformanceTrace\WhesvcToast',
             '\Microsoft\Windows\AccountHealth\RecoverabilityToastTask',
             '\Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem',
             '\Microsoft\Windows\UsageAndQualityInsights\UsageAndQualityInsights-MaintenanceTask',
             '\Microsoft\Windows\PushToInstall\LoginCheck',
             '\Microsoft\Windows\PushToInstall\Registration',
             '\Microsoft\Windows\CloudRestore\Backup',
             '\Microsoft\Windows\CloudRestore\Restore',
             '\Microsoft\Windows\AppListBackup\Backup',
             '\Microsoft\Windows\AppListBackup\BackupNonMaintenance',
             '\Microsoft\Windows\Speech\SpeechModelDownloadTask',
             '\Microsoft\Windows\WlanSvc\CDSSync',
             '\Microsoft\Windows\ConsentUX\UnifiedConsent\UnifiedConsentSyncTask',
             '\Microsoft\Windows\PI\Sqm-Tasks',
             '\Microsoft\Windows\DiskFootprint\StorageSense',
             '\Microsoft\Windows\DiskFootprint\Diagnostics',
             '\Microsoft\Windows\DiskCleanup\SilentCleanup',
             '\USER_ESRV_SVC_QUEENCREEK'
  $extraFolders = @('\Microsoft\Windows\DeviceDirectoryClient', '\Microsoft\Windows\input')
  if ($DisableWindowsAI) {
    $extraFolders += '\Microsoft\Windows\WindowsAI\ClickToDo', '\Microsoft\Windows\WindowsAI\Recall', '\Microsoft\Windows\WindowsAI\Settings'
  }
  if ($DisablePrinting) { $extraFolders += '\Microsoft\Windows\Printing' }
  $systemLockedOps = [System.Collections.Generic.List[string]]::new()
  if ($PauseUpdates) {
    $extraFolders += '\Microsoft\Windows\UpdateOrchestrator', '\Microsoft\Windows\WindowsUpdate', '\Microsoft\Windows\WaaSMedic'
  } else {
    foreach ($wuFolder in '\Microsoft\Windows\UpdateOrchestrator', '\Microsoft\Windows\WindowsUpdate', '\Microsoft\Windows\WaaSMedic') {
      try {
        $sub = $scheduler.GetFolder($wuFolder)
        foreach ($t in $sub.GetTasks(1)) {
          if (-not $t.Enabled) {
            try { $t.Enabled = $true }
            catch {
              if ($Live -and $_.Exception.GetBaseException().HResult -eq 0x80070005) { $systemLockedOps.Add("ENABLE|$($t.Path)") }
            }
          }
        }
      } catch {
        if ($Live -and $_.Exception.GetBaseException().HResult -eq 0x80070005) { $systemLockedOps.Add("ENABLE_FOLDER|$wuFolder") }
      }
    }
  }
  if ($DisableSearchIndex) { $taskPaths = @($taskPaths) + '\Microsoft\Windows\Shell\IndexerAutomaticMaintenance' }
  foreach ($fPath in $extraFolders) {
    try {
      $subFolder = $scheduler.GetFolder($fPath)
      foreach ($t in $subFolder.GetTasks(1)) {
        if ($t.Enabled) {
          try { $t.Enabled = $false }
          catch {
            if ($Live -and $_.Exception.GetBaseException().HResult -eq 0x80070005) { $systemLockedOps.Add("DISABLE|$($t.Path)") }
          }
        }
      }
    } catch {
      if ($Live -and $_.Exception.GetBaseException().HResult -eq 0x80070005) { $systemLockedOps.Add("DISABLE_FOLDER|$fPath") }
    }
  }
  # Defender's own tasks only fail while Defender is off. Windows may protect them, so a refusal is just a note.
  $quietTasks = @()
  if ($DisableDefender) {
    $quietTasks = @(
      ('Cache Maintenance', 'Cleanup', 'Scheduled Scan', 'Verification' |
        ForEach-Object { "\Microsoft\Windows\Windows Defender\Windows Defender $_" })
      '\Microsoft\Windows\ExploitGuard\ExploitGuard MDM policy Refresh'
    )
  }
  $taskPaths = @($taskPaths) + $quietTasks
  foreach ($path in $taskPaths) {
    try {
      $task = $folder.GetTask($path)
      if ($path -eq '\USER_ESRV_SVC_QUEENCREEK') {
        $folder.DeleteTask('USER_ESRV_SVC_QUEENCREEK', 0)
      } elseif ($task.Enabled) {
        $task.Enabled = $false
      }
    } catch {
      $hr = $_.Exception.GetBaseException().HResult
      # A missing task or parent folder is normal across Windows editions.
      if ($hr -notin 0x80070002, 0x80070003) {
        if ($Live -and $hr -eq 0x80070005 -and $path -ne '\USER_ESRV_SVC_QUEENCREEK') {
          $systemLockedOps.Add("DISABLE|$path")
        } elseif ($path -in $quietTasks) {
          "  NOTE scheduled task $path is protected by Windows; left as is"
        } else {
          Write-YaroFailure "scheduled task $path - $($_.Exception.Message)"
        }
      }
    }
  }
  if ($Live -and $systemLockedOps.Count -gt 0) {
    $listFile = Join-Path $LogDir 'pending-tasks.txt'
    $resFile = Join-Path $LogDir 'pending-tasks-result.txt'
    $helperName = 'YaroDisableSystemTasks'
    try {
      [IO.File]::WriteAllLines($listFile, $systemLockedOps, [Text.UTF8Encoding]::new($false))
      Remove-Item -LiteralPath $resFile -Force -ErrorAction SilentlyContinue
      $td = $scheduler.NewTask(0)
      $td.Settings.DisallowStartIfOnBatteries = $false
      $td.Settings.StopIfGoingOnBatteries = $false
      $td.Settings.ExecutionTimeLimit = 'PT1M'
      $td.Principal.RunLevel = 1
      $act = $td.Actions.Create(0)
      $act.Path = Join-Path $PSHOME 'powershell.exe'
      $listEsc = $listFile.Replace("'", "''")
      $resEsc = $resFile.Replace("'", "''")
      $act.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$s=New-Object -ComObject Schedule.Service;$s.Connect();$f=$s.GetFolder(''\'');$r=New-Object System.Collections.Generic.List[string];Get-Content -LiteralPath ''' + $listEsc + ''' -Encoding UTF8|ForEach-Object{$kv=$_ -split ''\|'',2;if($kv.Count -ne 2){return};$op=$kv[0];$p=$kv[1];try{if($op -eq ''DISABLE''){$t=$f.GetTask($p);if($t.Enabled){$t.Enabled=$false};$st=if($f.GetTask($p).Enabled){''ENABLED''}else{''DISABLED''}}elseif($op -eq ''ENABLE''){$t=$f.GetTask($p);if(-not $t.Enabled){$t.Enabled=$true};$st=if($f.GetTask($p).Enabled){''ENABLED''}else{''DISABLED''}}elseif($op -eq ''DISABLE_FOLDER''){$sf=$s.GetFolder($p);$rem=0;foreach($t in $sf.GetTasks(1)){if($t.Enabled){$t.Enabled=$false};if($sf.GetTask($t.Name).Enabled){$rem++}};$st=if($rem -eq 0){''DISABLED''}else{''ENABLED''}}elseif($op -eq ''ENABLE_FOLDER''){$sf=$s.GetFolder($p);$rem=0;foreach($t in $sf.GetTasks(1)){if(-not $t.Enabled){$t.Enabled=$true};if(-not $sf.GetTask($t.Name).Enabled){$rem++}};$st=if($rem -eq 0){''ENABLED''}else{''DISABLED''}}else{$st=''ERR''};$r.Add($_+''|''+$st)}catch{$r.Add($_+''|ERR'')}};[IO.File]::WriteAllLines(''' + $resEsc + ''',$r,[Text.UTF8Encoding]::new($false))"'
      $regTask = $folder.RegisterTaskDefinition($helperName, $td, 6, 'S-1-5-18', $null, 5)
      [void]$regTask.Run($null)
      for ($w = 0; $w -lt 50 -and $regTask.State -eq 4; $w++) { Start-Sleep -Milliseconds 200 }
      $sysResults = @{}
      if (Test-Path -LiteralPath $resFile -PathType Leaf) {
        foreach ($line in (Get-Content -LiteralPath $resFile -Encoding UTF8 -ErrorAction SilentlyContinue)) {
          $parts = $line -split '\|', 3
          if ($parts.Count -eq 3) { $sysResults["$($parts[0])|$($parts[1])"] = $parts[2] }
        }
      }
      $okCount = 0
      $unknownCount = 0
      foreach ($entry in $systemLockedOps) {
        $kv = $entry -split '\|', 2
        $op = $kv[0]; $p = $kv[1]
        $want = if ($op -like 'ENABLE*') { 'ENABLED' } else { 'DISABLED' }
        $state = if ($sysResults.ContainsKey($entry)) { $sysResults[$entry] } else { 'UNKNOWN' }
        if ($state -eq 'UNKNOWN' -and $op -in 'DISABLE', 'ENABLE') {
          try { $state = if ($folder.GetTask($p).Enabled) { 'ENABLED' } else { 'DISABLED' } } catch { $state = 'UNKNOWN' }
        }
        if ($state -eq $want) {
          $okCount++
        } elseif ($p -in $quietTasks) {
          "  NOTE scheduled task $p is protected by Windows; left as is"
        } elseif ($state -eq 'UNKNOWN') {
          $unknownCount++
          Write-YaroFailure "scheduled task $p status unavailable after SYSTEM pass"
        } else {
          Write-YaroFailure "scheduled task $p did not reach $want after SYSTEM pass (got $state)"
        }
      }
      if ($okCount -gt 0 -or $unknownCount -gt 0) {
        "  updated $okCount/$($systemLockedOps.Count) SYSTEM-ACL scheduled tasks (unknown: $unknownCount)"
      }
    } catch {
      "  NOTE could not update SYSTEM-ACL tasks: $($_.Exception.Message)"
    } finally {
      try { $folder.DeleteTask($helperName, 0) } catch { }
      Remove-Item -LiteralPath $listFile, $resFile -Force -ErrorAction SilentlyContinue
    }
  }
  $checkOneDriveTasks = Test-YaroOneDriveInactive
  if ($checkOneDriveTasks) {
    foreach ($t in $folder.GetTasks(1)) {
      if (-not $t.Enabled) { continue }
      if ($t.Name -like 'OneDrive Standalone Update Task*' -or ($t.Name -like 'OneDrive Reporting Task-S-1-*' -and (Test-YaroOneDriveReportingTask $t))) {
        try {
          $t.Enabled = $false
          "  disabled $($t.Name)"
        } catch {
          Write-YaroFailure "disable OneDrive task $($t.Name): $($_.Exception.Message)"
        }
      }
    }
  }
} catch { Write-YaroFailure "connect to Task Scheduler: $($_.Exception.Message)" }

# ---------- 13. Wallpaper ----------
if ($SetWallpaper) {
  "== Wallpaper"
  $Wp = $YaroWallpaperPath
  $YaroDir = $YaroLogDir
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Wp), $YaroDir | Out-Null
  $B64 = Join-Path $YaroDir 'yaro-wallpaper.b64'                              # clean install: from autounattend.xml
  $RepoPng = Join-Path $PSScriptRoot '..\assets\yaro-wallpaper-cream.png'      # Yaro-Apply.cmd: from the repository
  try {
    if (-not $Live -and (Test-Path -LiteralPath $B64)) {
      [IO.File]::WriteAllBytes($Wp, [Convert]::FromBase64String((Get-Content -LiteralPath $B64 -Raw -ErrorAction Stop)))
      Remove-Item -LiteralPath $B64 -Force -ErrorAction Stop
    } elseif (Test-Path -LiteralPath $RepoPng) {
      Copy-Item -LiteralPath $RepoPng -Destination $Wp -Force -ErrorAction Stop
    } elseif (-not (Test-Path -LiteralPath $Wp)) {
      throw 'Wallpaper image not found'
    }
    $Sw = Join-Path $PSScriptRoot 'SetWallpaper.ps1'
    $destination = Join-Path $YaroDir 'SetWallpaper.ps1'
    if ($Sw -ne $destination) { Copy-Item -LiteralPath $Sw -Destination $destination -Force -ErrorAction Stop }
    "  wallpaper: $Wp"
  } catch { Write-YaroFailure "wallpaper: $($_.Exception.Message)" }
} elseif (-not $Live) {
  $B64 = Join-Path $YaroLogDir 'yaro-wallpaper.b64'
  if (Test-Path -LiteralPath $B64) { Remove-Item -LiteralPath $B64 -Force -ErrorAction SilentlyContinue }
}

# ---------- 14. Default user profile (applies to every new user) ----------
"== Default user profile"
$profileList = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
$defaultProfile = [Microsoft.Win32.Registry]::GetValue($profileList, 'Default', $null)
if (-not $defaultProfile) { $defaultProfile = Join-Path $env:SystemDrive 'Users\Default' }
$defaultHive = Join-Path ([Environment]::ExpandEnvironmentVariables($defaultProfile)) 'NTUSER.DAT'
& reg.exe load 'HKU\YaroDefault' $defaultHive *> $null
if ($LASTEXITCODE -eq 0) {
  try {
    Set-YaroUserSettings 'HKU\YaroDefault'
    Set-YaroUserPolicies 'HKU\YaroDefault'
    $wallpaperRunOnce = 'HKU\YaroDefault\Software\Microsoft\Windows\CurrentVersion\RunOnce'
    $wallpaperCommand = 'powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}"' -f (Join-Path $YaroLogDir 'SetWallpaper.ps1')
    if ($SetWallpaper -and (Test-Path -LiteralPath $YaroWallpaperPath)) {
      Set-YaroRegistryValue 'HKU\YaroDefault\Control Panel\Desktop' 'Wallpaper' $YaroWallpaperPath 'REG_SZ'
      Set-YaroRegistryValue 'HKU\YaroDefault\Control Panel\Desktop' 'WallpaperStyle' '10' 'REG_SZ'
      Set-YaroRegistryValue $wallpaperRunOnce 'YaroWallpaper' "$wallpaperCommand -Once" 'REG_SZ'
    } elseif (-not $SetWallpaper) {
      $runOncePath = 'Registry::' + (Get-YaroRegistryPath $wallpaperRunOnce)
      $queued = [Microsoft.Win32.Registry]::GetValue((Get-YaroRegistryPath $wallpaperRunOnce), 'YaroWallpaper', $null)
      $legacyCommand = $wallpaperCommand.Replace('"', '')
      if ($queued -in $wallpaperCommand, "$wallpaperCommand -Once", $legacyCommand, "$legacyCommand -Once") {
        try { Remove-ItemProperty -LiteralPath $runOncePath -Name YaroWallpaper -ErrorAction Stop }
        catch { Write-YaroFailure "clear pending wallpaper: $($_.Exception.Message)" }
      }
    }
    Remove-YaroOneDriveStartup 'HKU\YaroDefault'
  } finally {
    $unloaded = $false
    for ($u = 0; $u -lt 5; $u++) {
      [gc]::Collect()
      [gc]::WaitForPendingFinalizers()
      & reg.exe unload 'HKU\YaroDefault' *> $null
      if ($LASTEXITCODE -eq 0) { $unloaded = $true; break }
      Start-Sleep -Milliseconds 300
    }
    if (-not $unloaded) { Write-YaroFailure "unload default user hive (exit $LASTEXITCODE)" }
  }
} else { Write-YaroFailure "could not load the default user hive: $defaultHive" }

if ($Live) {
  $userHive = "HKU\$($UserSid.Value)"
  if (Test-Path -LiteralPath "Registry::HKEY_USERS\$($UserSid.Value)") {
    Set-YaroUserPolicies $userHive
  } else { Write-YaroFailure "signed-in user's registry hive unavailable: $UserSid" }
  Set-YaroMachinePerformance
  Uninstall-YaroOneDrive
}

"Yaro Specialize.ps1 finished $(Get-Date)"
Stop-Transcript -ErrorAction SilentlyContinue | Out-Null
if ($Live) {
  if ($script:YaroFailures) { exit 2 }
  exit 0
}
