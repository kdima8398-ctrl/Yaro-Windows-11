# =============================================================================
#  Yaro - repository validator & autounattend.xml sync helper
#  Usage:
#    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\Test-YaroRepo.ps1
#    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\Test-YaroRepo.ps1 -Sync
# =============================================================================
param([switch]$Sync)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$failures = New-Object System.Collections.Generic.List[string]

function Fail([string]$Message) {
  $failures.Add($Message)
  Write-Host "  [FAIL] $Message" -ForegroundColor Red
}

function Pass([string]$Message) {
  Write-Host "  [OK]   $Message" -ForegroundColor Green
}

$embeddedScripts = @('YaroCommon.ps1', 'Specialize.ps1', 'FirstLogon.ps1', 'SetWallpaper.ps1')
$xmlPath = Join-Path $repo 'autounattend.xml'
$wallpaperPng = Join-Path $repo 'assets\yaro-wallpaper-cream.png'

if ($Sync) {
  Write-Host '== Syncing line endings and autounattend.xml...' -ForegroundColor Cyan
  foreach ($f in (@(Get-ChildItem (Join-Path $repo 'scripts') -File) + @(Get-ChildItem $repo -Filter '*.cmd' -File))) {
    $txt = [IO.File]::ReadAllText($f.FullName, $utf8NoBom) -replace "`r`n", "`n" -replace "`r", "`n"
    if (-not $txt.EndsWith("`n")) { $txt += "`n" }
    [IO.File]::WriteAllText($f.FullName, ($txt -replace "`n", "`r`n"), $utf8NoBom)
  }
  $lfFiles = @(Get-ChildItem $repo -Filter '*.md' -File) + @(Get-Item (Join-Path $repo '.gitattributes') -ErrorAction SilentlyContinue)
  $wfDir = Join-Path $repo '.github\workflows'
  if (Test-Path -LiteralPath $wfDir) { $lfFiles += @(Get-ChildItem $wfDir -Filter '*.yml' -File) }
  foreach ($f in $lfFiles) {
    $txt = [IO.File]::ReadAllText($f.FullName, $utf8NoBom) -replace "`r`n", "`n" -replace "`r", "`n"
    if (-not $txt.EndsWith("`n")) { $txt += "`n" }
    [IO.File]::WriteAllText($f.FullName, $txt, $utf8NoBom)
  }

  $xmlText = [IO.File]::ReadAllText($xmlPath, $utf8NoBom) -replace "`r`n", "`n" -replace "`r", "`n"
  foreach ($name in $embeddedScripts) {
    $scriptLf = ([IO.File]::ReadAllText((Join-Path "$repo\scripts" $name), $utf8NoBom)) -replace "`r`n", "`n"
    $esc = [Regex]::Escape($name)
    $pat = "(?s)(<File path=`"$esc`"><!\[CDATA\[).*?(\]\]></File>)"
    if ($xmlText -notmatch $pat) { throw "Missing <File path=`"$name`"> in autounattend.xml" }
    $xmlText = [Regex]::Replace($xmlText, $pat, { param($m) $m.Groups[1].Value + $scriptLf + $m.Groups[2].Value }, 1)
  }
  $b64Raw = [Convert]::ToBase64String([IO.File]::ReadAllBytes($wallpaperPng))
  $b64 = ($b64Raw -split '(.{100})' | Where-Object { $_ }) -join "`n"
  $xmlText = [Regex]::Replace($xmlText, '(?s)(<File path="yaro-wallpaper\.b64">).*?(</File>)', { param($m) $m.Groups[1].Value + $b64 + $m.Groups[2].Value }, 1)
  [IO.File]::WriteAllText($xmlPath, ($xmlText -replace "`n", "`r`n"), $utf8NoBom)
  Pass 'Synced embedded scripts, wallpaper b64, and line endings'
}

function Test-YaroCSharp5Ast($Ast, [string]$Label) {
  $addTypes = $Ast.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Add-Type'
  }, $true)
  foreach ($cmd in $addTypes) {
    if ($cmd.Extent.Text -match '\$"') {
      $script:astErrCount++
      Fail "C# 6+ string interpolation found inside Add-Type in $Label line $($cmd.Extent.StartLineNumber)"
    }
  }
}

Write-Host '== 1. PowerShell 5.1 AST & C# 5 checks' -ForegroundColor Cyan
$script:astErrCount = 0
foreach ($f in Get-ChildItem (Join-Path $repo 'scripts') -Filter '*.ps1' -File) {
  $tokens = $null; $errs = $null
  $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errs)
  foreach ($e in $errs) { $script:astErrCount++; Fail "AST error in scripts\$($f.Name) line $($e.Extent.StartLineNumber): $($e.Message)" }
  Test-YaroCSharp5Ast $ast "scripts\$($f.Name)"
}
foreach ($cmdName in 'Yaro-Remove-Defender-WIM.cmd', 'Yaro-DNS.cmd') {
  $raw = [IO.File]::ReadAllText((Join-Path $repo $cmdName), $utf8NoBom)
  $parts = $raw -split '(?m)^:: __YARO_PS_START__\r?$', 2
  if ($parts.Count -ne 2) { Fail "Missing :: __YARO_PS_START__ marker in $cmdName"; continue }
  $tokens = $null; $errs = $null
  $ast = [System.Management.Automation.Language.Parser]::ParseInput($parts[1], [ref]$tokens, [ref]$errs)
  foreach ($e in $errs) { $script:astErrCount++; Fail "AST error in $cmdName PS block line $($e.Extent.StartLineNumber): $($e.Message)" }
  Test-YaroCSharp5Ast $ast $cmdName
}
if ($script:astErrCount -eq 0) { Pass 'All .ps1 files and embedded .cmd PowerShell blocks parsed with 0 AST/C#5 errors' }

Write-Host '== 2. autounattend.xml validity, 259-char limit & exact sync' -ForegroundColor Cyan
try {
  $xml = [xml]::new()
  $xml.PreserveWhitespace = $true
  $xml.Load($xmlPath)
  $ns = [Xml.XmlNamespaceManager]::new($xml.NameTable)
  $ns.AddNamespace('u', 'urn:schemas-microsoft-com:unattend')
  $maxLen = 0
  foreach ($n in $xml.SelectNodes('//u:RunSynchronousCommand/u:Path | //u:SynchronousCommand/u:CommandLine', $ns)) {
    $len = $n.InnerText.Length
    if ($len -gt $maxLen) { $maxLen = $len }
    if ($len -gt 259) { Fail "autounattend.xml $($n.Name) exceeds 259-char limit ($len chars)" }
  }
  $syncFailed = $false
  $presentPaths = @($xml.unattend.Extensions.File | ForEach-Object { $_.path })
  foreach ($reqPath in ($embeddedScripts + 'yaro-wallpaper.b64')) {
    if ($reqPath -notin $presentPaths) {
      $syncFailed = $true
      Fail "autounattend.xml is missing required <File path=`"$reqPath`">"
    }
  }
  foreach ($node in $xml.unattend.Extensions.File) {
    if ($node.path -eq 'yaro-wallpaper.b64') {
      $dec = [Convert]::FromBase64String($node.InnerText)
      $s1 = ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($dec))).Replace('-', '')
      $s2 = (Get-FileHash -LiteralPath $wallpaperPng -Algorithm SHA256).Hash
      if ($s1 -ne $s2) { $syncFailed = $true; Fail 'yaro-wallpaper.b64 SHA256 does not match assets\yaro-wallpaper-cream.png' }
    } else {
      $disk = ([IO.File]::ReadAllText((Join-Path "$repo\scripts" $node.path), $utf8NoBom)) -replace "`r`n", "`n"
      if ($disk -cne ($node.InnerText -replace "`r`n", "`n")) {
        $syncFailed = $true
        Fail "autounattend.xml embedded $($node.path) is out of sync with scripts\$($node.path) (run with -Sync)"
      }
    }
  }
  if (-not $syncFailed -and $maxLen -le 259) { Pass "autounattend.xml valid, synced, max RunSynchronous length = $maxLen/259" }
} catch {
  Fail "autounattend.xml parse error: $($_.Exception.Message)"
}

# Sign-in regression checks. Synthetic boot data only. Do not write to the real BCD.
. (Join-Path $repo 'scripts\YaroBoot.ps1')
$firstId = '{11111111-1111-1111-1111-111111111111}'
$otherId = '{22222222-2222-2222-2222-222222222222}'
$menuLines = @("default $firstId","displayorder $firstId","   $otherId","timeout 30")
$currentLine = "identifier $firstId"
$good = ConvertFrom-YaroBootMenu $menuLines $currentLine
if (!$good.CurrentIsSafeDefault -or $good.Timeout -ne 30) { Fail 'Current default OS not recognized' }
if ((ConvertFrom-YaroBootMenu $menuLines "identifier $otherId").CurrentIsSafeDefault) { Fail 'Other default OS accepted' }
if ((ConvertFrom-YaroBootMenu $menuLines @()).CurrentIsSafeDefault) { Fail 'Missing current OS accepted' }
if ((ConvertFrom-YaroBootMenu ($menuLines + "bootsequence $otherId") $currentLine).CurrentIsSafeDefault) { Fail 'Pending boot override accepted' }
if ((ConvertFrom-YaroBootMenu ($menuLines + "default $otherId") $currentLine).CurrentIsSafeDefault) { Fail 'Ambiguous boot default accepted' }
$singleRejected = $false
try { $null = ConvertFrom-YaroBootMenu @("default $firstId","displayorder $firstId","timeout 30") $currentLine }
catch { $singleRejected = $true }
if (!$singleRejected) { Fail 'Single boot menu accepted' }
$setupCode = [IO.File]::ReadAllText((Join-Path $repo 'scripts\Specialize.ps1'))
if ($setupCode -match 'Hello\.Face\*|PassportForWork') { Fail 'Setup must preserve Windows Hello' }
$perfCode = [IO.File]::ReadAllText((Join-Path $repo 'scripts\YaroPerformance.ps1'))
if ($perfCode -notmatch 'Get-YaroTimeout -RequireCurrent') { Fail 'Missing default OS guard' }
if ($xml.SelectNodes('//u:AutoLogon',$ns).Count -ne 0) { Fail 'Unexpected automatic sign-in configuration' }
$localNames = $xml.SelectNodes('//u:UserAccounts/u:LocalAccounts/u:LocalAccount/u:Name',$ns)
if ($localNames.Count -ne 1 -or $localNames[0].InnerText -ne 'User') { Fail 'Stock answer file must have exactly one local User' }

Write-Host '== 3. Batch (.cmd) safety checks' -ForegroundColor Cyan
$cmdErr = 0
$cmdFiles = @(
  (Join-Path $repo 'Yaro-Apply.cmd'),
  (Join-Path $repo 'Yaro-DNS.cmd'),
  (Join-Path $repo 'Yaro-Remove-Defender-WIM.cmd'),
  (Join-Path $repo 'Yaro-Trace.cmd'),
  (Join-Path $repo 'Yaro-Minimize-Codex.cmd'),
  (Join-Path $repo 'Yaro-Performance.cmd'),
  (Join-Path $repo 'scripts\Remove-Defender-Live.cmd')
)
foreach ($f in $cmdFiles) {
  $name = Split-Path -Leaf $f
  $lines = ([IO.File]::ReadAllText($f, $utf8NoBom) -replace "`r`n", "`n") -split "`n"
  $hasDde = $false
  $depth = 0
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $l = $lines[$i]
    if ($l -match '^:: __YARO_PS_START__') { break }
    if ($l -match 'DisableDelayedExpansion') { $hasDde = $true }
    if ($l -match '^\s*(::|rem\b)') { continue }
    $clean = [Regex]::Replace($l, '"[^"]*"', '') -replace '\^[\(\)]', ''
    if ($depth -gt 0 -and ($clean -match '\([A-Za-z]+\)')) {
      $cmdErr++; Fail "${name}:$($i + 1) unquoted (...) token inside parenthesized block: $($l.Trim())"
    }
    if ($l -match '\bicacls\b' -and $l -match '\b(Everyone|Administrators):') {
      $cmdErr++; Fail "${name}:$($i + 1) localized icacls principal name (use SID *S-1-...)"
    }
    if ($l -match '(?i)\bfor\s+/f\b.*usebackq.*\(`".*"`\)') {
      $cmdErr++; Fail "${name}:$($i + 1) for /f usebackq command starts AND ends with double quotes (cmd.exe /c strips outer quotes!)"
    }
    $depth = [Math]::Max(0, $depth + ([Regex]::Matches($clean, '\(')).Count - ([Regex]::Matches($clean, '\)')).Count)
  }
  if (-not $hasDde) { $cmdErr++; Fail "$name missing DisableDelayedExpansion" }
}
if ($cmdErr -eq 0) { Pass 'All .cmd files passed DelayedExpansion, SID, and parenthesis-block checks' }

Write-Host '== 4. Encoding (UTF-8 no BOM) & .gitattributes EOL checks' -ForegroundColor Cyan
$eolErr = 0
$crlfList = @(Get-ChildItem (Join-Path $repo 'scripts') -File) + @(Get-ChildItem $repo -Filter '*.cmd' -File) + @(Get-Item $xmlPath)
$lfList = @(Get-ChildItem $repo -Filter '*.md' -File) + @(Get-Item (Join-Path $repo '.gitattributes'))
$wfDir = Join-Path $repo '.github\workflows'
if (Test-Path -LiteralPath $wfDir) { $lfList += @(Get-ChildItem $wfDir -Filter '*.yml' -File) }

foreach ($f in ($crlfList + $lfList)) {
  $b = [IO.File]::ReadAllBytes($f.FullName)
  $rel = $f.FullName.Substring($repo.Length + 1)
  if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) {
    $eolErr++; Fail "UTF-8 BOM found in $rel"
  }
  $s = $utf8NoBom.GetString($b)
  if ($f -in $lfList) {
    if ($s.Contains("`r")) { $eolErr++; Fail "CR (CRLF) found in LF file $rel" }
  } else {
    $rem = $s -replace "`r`n", ''
    if ($rem.Contains("`n") -or $rem.Contains("`r")) { $eolErr++; Fail "Non-CRLF line ending in $rel" }
  }
}
if ($eolErr -eq 0) { Pass 'All repository files are UTF-8 without BOM with strict CRLF/LF line endings' }

Write-Host '== 5. Regression guards, README option sync & runtime smoke test' -ForegroundColor Cyan
$regErr = 0
$specText = [IO.File]::ReadAllText((Join-Path $repo 'scripts\Specialize.ps1'), $utf8NoBom)
$commonText = [IO.File]::ReadAllText((Join-Path $repo 'scripts\YaroCommon.ps1'), $utf8NoBom)
$dnsText = [IO.File]::ReadAllText((Join-Path $repo 'Yaro-DNS.cmd'), $utf8NoBom)
$badPatterns = @(
  @{ Text = $specText; File = 'Specialize.ps1'; Regex = 'OverlayTestMode|LargeSystemCache[''"]\s*[''"]1|SystemResponsiveness[''"]\s*[''"]0[''"]|''DisablePagingExecutive''\s*''1''|''SvcHostSplitThresholdInKB''\s*''0xffffffff''|''DODownloadMode''\s*''100''|''State''\s*''0x00023e00''|\$disableSvcs\s*=[\s\S]{0,400}''SharedAccess''|Get-ScheduledTask|Disable-ScheduledTask|\*S-1-1-0:\(RX\)|\$offLoggers\s*=\s*[\s\S]{0,120}(?:DiagLog|WdiContextLog)'; Why = 'blacklisted tweak, forced SvcHostSplitThresholdInKB 0xffffffff, deprecated DODownloadMode 100, inverted WinTrust 0x23e00, disabling SharedAccess (breaks WSL2), CIM ScheduledTasks, (RX) deny ACL, or disabling DPS ETW loggers' },
  @{ Text = $commonText; File = 'YaroCommon.ps1'; Regex = "'State'\s*'0x00023e00'|'SeparateProcess'\s*'1'|'StartupDelayInMSec'\s*'0'|'EnableSuperfetch'\s*'0'|Disable-MMAgent\s+-ApplicationLaunchPrefetching"; Why = 'inverted WinTrust 0x23e00, forced SeparateProcess=1, StartupDelayInMSec=0, legacy EnableSuperfetch=0, or disabling ApplicationLaunchPrefetching' },
  @{ Text = $dnsText; File = 'Yaro-DNS.cmd'; Regex = '& \$curl --http2\b'; Why = 'unconditional curl --http2 (unsupported by built-in Windows Schannel curl)' }
)
foreach ($bp in $badPatterns) {
  if ($bp.Text -match $bp.Regex) { $regErr++; Fail "Regression in $($bp.File): matched $($bp.Why)" }
}
if ($commonText -notmatch '-bnot\s+0x200' -or $specText -notmatch '-bnot\s+0x200') {
  $regErr++; Fail 'WinTrust bit 0x200 (WTPF_IGNOREREVOKATION) clearing guard missing in YaroCommon.ps1 or Specialize.ps1'
}
if ($specText -notmatch "'DODownloadMode'\s*'99'") {
  $regErr++; Fail "Specialize.ps1 must set Delivery Optimization DODownloadMode = 99 (Simple)"
}
foreach ($reqKey in 'DisableOneSettingsDownloads', 'DisableInstallTracing', 'EnableFontProviders', 'EnableWindowsBackup', 'DisableGraphRecentItems', 'AllowSearchToUseLocation') {
  if ($specText -notmatch [Regex]::Escape("'$reqKey'")) {
    $regErr++; Fail "Specialize.ps1 is missing required policy $reqKey"
  }
}

$optNames = [Regex]::Matches($commonText, '(?m)^(\$[A-Za-z0-9_]+)\s*=\s*(?:\$true|\$false|\$null)\b') | ForEach-Object { $_.Groups[1].Value }
foreach ($docName in 'README.md', 'README.ru.md') {
  $docText = [IO.File]::ReadAllText((Join-Path $repo $docName), $utf8NoBom)
  foreach ($opt in $optNames) {
    if ($docText -notmatch [Regex]::Escape("``$opt``")) {
      $regErr++; Fail "Option $opt in YaroCommon.ps1 is missing from $docName"
    }
  }
}

. (Join-Path $repo 'scripts\YaroCommon.ps1')
$apps = Get-YaroRemoveApps
$stock = $xml.SelectNodes('/u:unattend/u:settings[@pass="oobeSystem"]/u:component[@name="Microsoft-Windows-Shell-Setup"]/u:UserAccounts/u:LocalAccounts/u:LocalAccount',$ns)
if ($stock.Count -ne 1 -or $xml.SelectNodes('//u:LocalAccount',$ns).Count -ne 1) {
  Fail 'Expected one OOBE local account'
} else {
  $account = $stock[0]
  if ($account.GetAttribute('action','http://schemas.microsoft.com/WMIConfig/2002/State') -ne 'add' -or
      $account.Name -cne 'User' -or $account.DisplayName -cne 'User' -or $account.Group -ne 'Administrators' -or
      $account.SelectNodes('u:Password/u:Value',$ns).Count -ne 1 -or
      $account.SelectSingleNode('u:Password/u:Value',$ns).InnerText.Length -ne 0 -or
      $account.Password.PlainText -ne 'true') { Fail 'Expected User with an explicit blank password' }
}
if ($xml.SelectNodes('//u:DomainAccounts | //u:AdministratorPassword',$ns).Count -or
    $xml.SelectNodes('//u:OOBE/u:HideOnlineAccountScreens[text()="true"]',$ns).Count -ne 1) { Fail 'Unexpected OOBE identity configuration' }
$checkSid = 'S-1-5-21-1-2-3-1001'
$local = [pscustomobject]@{Name='User'; PrincipalSource='Local'; Enabled=$true; SID=$checkSid}
$extra = [pscustomobject]@{Name='Extra'; PrincipalSource='Local'; Enabled=$false; SID='S-1-5-21-1-2-3-1002'}
if (!(Test-YaroSetupIdentity @($local,$extra) $checkSid)) { Fail 'Valid clean setup rejected' }
if (Test-YaroSetupIdentity @($local) $extra.SID) { Fail 'Wrong first sign-in accepted' }
$extra.Enabled=$true
if (Test-YaroSetupIdentity @($local,$extra) $checkSid) { Fail 'Extra enabled account accepted' }
$local.PrincipalSource='MicrosoftAccount'
if (Test-YaroSetupIdentity @($local) $checkSid) { Fail 'Connected identity accepted' }
if ($apps.Count -lt 40 -or ('Microsoft.XboxGameOverlay' -notin $apps)) {
  $regErr++; Fail "Get-YaroRemoveApps sanity check failed (count=$($apps.Count))"
}
$ms = Test-YaroModernStandby
if ($ms -isnot [bool]) { $regErr++; Fail 'Test-YaroModernStandby did not return [bool]' }
if ($regErr -eq 0) { Pass "Guards, README options ($($optNames.Count) synced), and YaroCommon runtime checks passed (ModernStandby=$ms)" }

Write-Host ''
if ($failures.Count -gt 0) {
  Write-Host "FAILED: $($failures.Count) check(s) failed." -ForegroundColor Red
  exit 1
}
Write-Host 'ALL CHECKS PASSED (0 failures).' -ForegroundColor Green
exit 0
