# =============================================================================
#  Yaro - settings of the signed-in user and power plan (part 2 of 2)
#  Runs at the first sign-in after Windows Setup, or via Yaro-Apply.cmd.
#  Clean install log: %SystemRoot%\Setup\Scripts\Yaro\FirstLogon.log
#  Installed Windows: %LOCALAPPDATA%\Yaro\FirstLogon.log
# =============================================================================
param([switch]$Setup)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'YaroCommon.ps1')
if ($null -eq $SetWallpaper) { $SetWallpaper = [bool]$Setup }
$ErrorActionPreference = 'Continue'
$LogDir = if ($Setup) { $YaroLogDir } else { Join-Path $env:LOCALAPPDATA 'Yaro' }
New-Item -ItemType Directory -Force -Path $LogDir -ErrorAction Stop | Out-Null
Start-Transcript -Path (Join-Path $LogDir 'FirstLogon.log') -Append -ErrorAction Stop | Out-Null
"Yaro FirstLogon.ps1 started $(Get-Date) as $env:USERNAME"

if ($Setup) {
  $status = Join-Path $LogDir 'LocalAccount.txt'
  try {
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $accounts = @(Get-LocalUser -ErrorAction Stop)
    if (!(Test-YaroSetupIdentity -Accounts $accounts -CurrentSid $sid)) {
      throw 'Expected a single enabled local User matching the first session. Check the USB answer file and other provisioning tools.'
    }
    $policy = Get-ItemPropertyValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name NoConnectedUser -ErrorAction Stop
    $console = Get-ItemPropertyValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -Name LimitBlankPasswordUse -ErrorAction Stop
    if ($policy -notin 1,3 -or $console -ne 1) { throw 'Local account policies could not be verified.' }
    'OK: User is the only enabled account, matches this session and is local. Password not tested.' |
      Set-Content -LiteralPath $status -Encoding UTF8 -ErrorAction Stop
  } catch {
    $problem = "Yaro setup account check failed: $($_.Exception.Message) No accounts or passwords were changed."
    Write-YaroFailure $problem
    $problem | Set-Content -LiteralPath $status -Encoding UTF8
    Stop-Transcript -ErrorAction SilentlyContinue | Out-Null
    throw $problem
  }
}

"== Current user settings"
# On live runs, flush guessed Explorer folder views only once (when FolderType is not yet NotSpecified)
# so re-running Yaro-Apply.cmd preserves user-customized folder layouts.
$flushedBags = $false
if (-not $Setup) {
  $folderTypeCur = [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags\AllFolders\Shell', 'FolderType', $null)
  if ($folderTypeCur -cne 'NotSpecified') {
    foreach ($bagKey in 'Bags', 'BagMRU') {
      $bagPath = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\$bagKey"
      if (Test-Path -LiteralPath $bagPath) {
        Remove-Item -LiteralPath $bagPath -Recurse -Force -ErrorAction SilentlyContinue
        $flushedBags = $true
      }
    }
  }
}
$shellChangesBefore = $script:YaroShellChanges
Set-YaroUserSettings 'HKCU'
$shellChanged = $flushedBags -or ($script:YaroShellChanges -gt $shellChangesBefore)
if ($Setup) {
  Set-YaroUserPolicies 'HKCU'
  Set-YaroMachinePerformance
  $currentSid = ([Security.Principal.WindowsIdentity]::GetCurrent()).User.Value
  Remove-YaroCoreAI $currentSid
  Uninstall-YaroOneDrive
}

Remove-YaroOneDriveStartup 'HKCU'

"== Leftover apps of the current user"
Remove-YaroInstalledApps

"== Wallpaper"
$Sw = Join-Path $PSScriptRoot 'SetWallpaper.ps1'
if (-not $SetWallpaper) {
  "  skipped (Yaro wallpaper is off)"
} elseif ((Test-Path -LiteralPath $Sw) -and (Test-Path -LiteralPath $YaroWallpaperPath)) {
  try { & $Sw -Once:$Setup } catch { Write-YaroFailure "wallpaper: $($_.Exception.Message)" }
} else {
  Write-YaroFailure 'wallpaper script or image not found'
}

if (-not $Setup) {
  if ($shellChanged -and (Get-Process -Name 'explorer' -ErrorAction SilentlyContinue)) {
    Stop-Process -Name 'explorer' -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 600
    if (-not (Get-Process -Name 'explorer' -ErrorAction SilentlyContinue)) {
      Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe')
    }
  } elseif (-not $shellChanged) {
    '  Explorer settings unchanged (folder views and shell preserved)'
  }
}

"Yaro FirstLogon.ps1 finished $(Get-Date)"
Stop-Transcript -ErrorAction SilentlyContinue | Out-Null
if (-not $Setup -and $script:YaroFailures) { exit 2 }
