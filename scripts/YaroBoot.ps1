# Read-only boot checks. Never select or delete an OS on behalf of the user.
function ConvertFrom-YaroBootMenu([string[]]$Manager, [string[]]$Current) {
  $id = '\{[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\}'
  $entries = @()
  $defaults = @()
  $currentIds = @()
  $timeouts = @()
  $listing = $false
  $override = $false
  foreach ($line in $Manager) {
    if ($line -match "^displayorder\s+($id)\s*$") {
      $entries += $Matches[1]
      $listing = $true
      continue
    }
    if ($listing -and $line -match "^\s+($id)\s*$") { $entries += $Matches[1]; continue }
    $listing = $false
    if ($line -match "^default\s+($id)\s*$") { $defaults += $Matches[1] }
    if ($line -match '^timeout\s+(\d+)\s*$') { $timeouts += [int]$Matches[1] }
    if ($line -match '^bootsequence\s+') { $override = $true }
  }
  foreach ($line in $Current) {
    if ($line -match "^identifier\s+($id)\s*$") { $currentIds += $Matches[1] }
  }
  if ($timeouts.Count -ne 1 -or @($entries | Sort-Object -Unique).Count -lt 2) {
    throw 'No recognized multi-boot menu. No boot changes.'
  }
  $verified = $defaults.Count -eq 1 -and $currentIds.Count -eq 1 -and
              $defaults[0] -eq $currentIds[0] -and $entries -contains $currentIds[0] -and !$override
  [pscustomobject]@{ Timeout=$timeouts[0]; Entries=$entries.Count; CurrentIsSafeDefault=$verified }
}

function Get-YaroBootMenu {
  $manager = @(bcdedit.exe /enum '{bootmgr}' /v)
  if ($LASTEXITCODE) { throw 'Cannot read BCD. Run audit as administrator.' }
  $current = @(bcdedit.exe /enum '{current}' /v)
  if ($LASTEXITCODE) { $current = @() }
  ConvertFrom-YaroBootMenu -Manager $manager -Current $current
}

function Get-YaroTimeout([switch]$RequireCurrent) {
  $menu = Get-YaroBootMenu
  if ($RequireCurrent -and !$menu.CurrentIsSafeDefault) {
    throw 'Current Windows is not the verified default or another boot is pending. Check msconfig > Boot. Timeout unchanged.'
  }
  $menu.Timeout
}

function Show-YaroSignInAudit {
  $dir = Join-Path $env:SystemRoot 'Setup\Scripts\Yaro'
  $log = Join-Path $dir 'FirstLogon.log'
  $scripts = Test-Path -LiteralPath (Join-Path $dir 'FirstLogon.ps1') -PathType Leaf -ErrorAction SilentlyContinue
  $first = Test-Path -LiteralPath $log -PathType Leaf -ErrorAction SilentlyContinue
  "Running Windows: $env:SystemRoot. Yaro USB setup script found: $scripts. Setup first-logon log found: $first."
  if (!$scripts -and !$first) { Write-Warning 'No visible Yaro USB markers. Check the Windows installation and USB answer file.' }
  try {
    $u = Get-CimInstance Win32_UserAccount -Filter "LocalAccount=True AND Name='User'" -ErrorAction Stop
    if ($u) {
      $same = $u.SID -eq [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
      "Stock local User exists. Enabled: $(!$u.Disabled). Current session has the same SID: $same."
    } else { 'Stock local User not found. Custom names and renamed accounts are possible.' }
  } catch { Write-Warning 'Local account status unavailable.' }
  try {
    $menu = Get-YaroBootMenu
    "Boot entries: $($menu.Entries). Timeout: $($menu.Timeout) s. Running Windows verified as default: $($menu.CurrentIsSafeDefault)."
    if (!$menu.CurrentIsSafeDefault) { Write-Warning 'Review the default OS in msconfig > Boot before restarting.' }
  } catch { Write-Host "Boot menu: $_" }
}

# Direct execution provides a standalone, read-only check after sign-in.
if ($MyInvocation.InvocationName -ne '.') { Show-YaroSignInAudit }
