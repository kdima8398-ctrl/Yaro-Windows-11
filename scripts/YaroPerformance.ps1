# Windows PowerShell 5.1. Audit by default. See README for examples.
[CmdletBinding(SupportsShouldProcess=$true)]
param(
 [ValidateSet('Audit','Apply','Restore')][string]$Mode='Audit',
 [ValidateSet('Power','Pagefile','Explorer','Search','Boot','Ethernet','RSS')][string[]]$Feature,
 [int]$InterfaceIndex=0
)
$ErrorActionPreference='Stop'
$root='HKLM:\SOFTWARE\Yaro\PerformanceV1'
$mm='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
$explorerPolicy='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'
$searchPolicy='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'
$guidPattern='[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}'
function Get-YaroScheme {
 $s=powercfg.exe /getactivescheme
 if($LASTEXITCODE -or "$s" -notmatch $guidPattern){throw 'Cannot identify active power plan'}
 $Matches[0]
}
function Get-YaroEpp([string]$plan){
 $lines=@(powercfg.exe /qh $plan SUB_PROCESSOR PERFEPP)
 if($LASTEXITCODE){throw 'EPP not supported'}
 $values=@($lines | Where-Object {$_ -match '0x[0-9a-f]{8}\s*$'})
 if($values.Count -lt 2){throw 'Cannot read EPP'}
 [Convert]::ToInt32(($values[-2].Trim() -split '0x')[-1],16)
}
function Get-YaroTimeout {
 $b=@(bcdedit.exe /enum '{bootmgr}' /v)
 if($LASTEXITCODE){throw 'Cannot read BCD (run as Administrator)'}
 $list=$false
 $count=0
 $timeout=$null
 foreach($line in $b){
  if($line -match '^timeout\s+(\d+)\s*$'){$timeout=[int]$Matches[1]}
  if($line -match "^displayorder\s+\{$guidPattern\}\s*$"){$list=$true;$count++;continue}
  if($list -and $line -match "^\s+\{$guidPattern\}\s*$"){$count++;continue}
  $list=$false
 }
 if($null -eq $timeout -or $count -lt 2){throw 'No recognized multi-boot menu'}
 $timeout
}
function Get-YaroBase($r){
 if(!$r.Enabled -or $r.BaseProcessorGroup -ne 0 -or $r.MaxProcessorGroup -ne 0 -or $r.NumberOfReceiveQueues -lt 2){return}
 $eligible=@($r.RssProcessorArray | Where-Object {$_.ProcessorGroup -eq 0 -and $_.ProcessorNumber -gt 0 -and $_.ProcessorNumber -le $r.MaxProcessorNumber} | Select-Object -ExpandProperty ProcessorNumber | Sort-Object -Unique)
 if($eligible.Count -ge $r.MaxProcessors -and $r.MaxProcessors -ge 2){$eligible[0]}
}
function Get-YaroWired {
 Get-NetAdapter -Physical | Where-Object {$_.HardwareInterface -and $_.InterfaceType -eq 6 -and $_.NdisPhysicalMedium -in 0,14}
}
function Show-YaroAudit {
 Get-CimInstance Win32_Processor | Format-Table Name,NumberOfCores,NumberOfLogicalProcessors
 Get-CimInstance Win32_VideoController | Format-Table Name,DriverVersion,CurrentRefreshRate
 Get-CimInstance Win32_ComputerSystem | Format-List AutomaticManagedPagefile
 Get-CimInstance Win32_PageFileUsage | Format-Table Name,AllocatedBaseSize,CurrentUsage
 try{$plan=Get-YaroScheme; "Active plan $plan AC EPP=$(Get-YaroEpp $plan)"}catch{Write-Warning $_}
 try{"Boot menu timeout: $(Get-YaroTimeout) s"}catch{Write-Host "Boot menu timeout: $_"}
 "Explorer DisableGraphRecentItems=$((Get-ItemProperty $explorerPolicy -ErrorAction SilentlyContinue).DisableGraphRecentItems)"
 "Search AllowSearchToUseLocation=$((Get-ItemProperty $searchPolicy -ErrorAction SilentlyContinue).AllowSearchToUseLocation)"
 try{
  foreach($a in Get-YaroWired){
   $r=$a | Get-NetAdapterRss -ErrorAction SilentlyContinue
   "Ethernet ifIndex=$($a.ifIndex) $($a.InterfaceDescription) $($a.Status) RSS=$($r.Enabled) base=$($r.BaseProcessorNumber) queues=$($r.NumberOfReceiveQueues)"
   $a | Get-NetAdapterAdvancedProperty -AllProperties -ErrorAction SilentlyContinue | Where-Object RegistryKeyword -in '*EEE','EEE','AdvancedEEE','GreenEthernet','*RssBaseProcNumber' | Format-Table RegistryKeyword,RegistryValue
  }
 }catch{Write-Warning $_}
 try{
  'Top GPU engines by process (peak utilization over 3 samples, %)'
  $samples=foreach($i in 1..3){
   if($i -gt 1){Start-Sleep 1}
   Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine | Where-Object UtilizationPercentage -gt 0 | ForEach-Object {
    if($_.Name -match '^pid_(\d+)_.*engtype_(.+)$'){
     [pscustomobject]@{Id=[int]$Matches[1];Engine=$Matches[2];Peak=$_.UtilizationPercentage}
    }
   }
  }
  $samples | Group-Object Id,Engine | ForEach-Object {$_.Group | Sort-Object Peak -Descending | Select-Object -First 1} | Sort-Object Peak -Descending | Select-Object -First 10 Id,@{n='Process';e={(Get-Process -Id $_.Id -ErrorAction SilentlyContinue).Name}},Engine,Peak | Format-Table
 }catch{Write-Warning 'GPU counters unavailable'}
 try{
  Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" | Format-Table PercentDPCTime,PercentInterruptTime,InterruptsPersec
 }catch{Write-Warning 'Processor counters unavailable'}
 'Use Yaro-Trace.cmd and WPA for individual DPC/ISR durations by driver.'
 if(Test-Path $root){'Saved settings:';(Get-Item $root).GetValueNames()}
}
# Save before writing. Retain the original across repeated runs.
function Invoke-YaroChange($key,$target,[scriptblock]$read,[scriptblock]$write){
 $saved=if(Test-Path $root){(Get-Item $root).GetValue($key)}
 $old=& $read
 if($Mode -eq 'Restore'){
  if(!$saved){Write-Host "No backup for $key";return $false}
  $record=$saved | ConvertFrom-Json
  if("$old" -ne "$($record.After)" -and "$old" -ne "$($record.Before)"){throw "$key changed externally. Backup retained."}
  $target=$record.Before
 }else{
  if("$old" -eq "$target"){Write-Host "$key already configured";return $false}
  if($saved){throw "$key has a backup. Restore first."}
 }
 if(!$PSCmdlet.ShouldProcess($key,"$Mode $old -> $target")){return $false}
 if($Mode -eq 'Apply'){
  if(!(Test-Path $root)){$null=New-Item $root -Force}
  $json=@{Before=$old;After=$target;Time=(Get-Date -Format o)} | ConvertTo-Json -Compress
  $null=New-ItemProperty -LiteralPath $root -Name $key -Value $json -PropertyType String
 }
 if("$old" -ne "$target"){& $write $target}
 $actual=& $read
 if("$actual" -ne "$target"){throw "Verification failed for $key. Backup retained."}
 if($Mode -eq 'Restore'){Remove-ItemProperty -LiteralPath $root -Name $key}
 Write-Host "$key verified: $old -> $target"
 return $true
}
function Invoke-YaroPolicyChange($keyName,$policyPath,$propName,$targetValue){
 $null=Invoke-YaroChange $keyName $targetValue {
  $v=(Get-ItemProperty $policyPath -ErrorAction SilentlyContinue).$propName
  if($null -eq $v){'absent'}else{if($Mode -eq 'Apply' -and $v -ne $targetValue){throw "Existing $propName policy preserved"};$v}
 } {
  param($v)
  if($v -eq 'absent'){Remove-ItemProperty $policyPath -Name $propName}
  else{
   if(!(Test-Path $policyPath)){$null=New-Item $policyPath -Force}
   $null=New-ItemProperty -LiteralPath $policyPath -Name $propName -Value ([int]$v) -PropertyType DWord -Force
  }
 }
}
function Invoke-YaroOption($option){
 switch($option){
  'Power'{
   $plan=Get-YaroScheme
   $ac=Get-YaroEpp $plan
   if($ac -lt 0 -or $ac -gt 100){throw 'Unknown EPP range'}
   $null=Invoke-YaroChange "Power-$plan" 0 {Get-YaroEpp $plan} {
    param($v)
    if((Get-YaroScheme) -ne $plan){throw 'Power plan changed'}
    powercfg.exe /setacvalueindex $plan SUB_PROCESSOR PERFEPP ([int]$v) *> $null
    if($LASTEXITCODE){throw 'EPP write failed'}
    powercfg.exe /setactive $plan *> $null
    if($LASTEXITCODE){throw 'Plan activation failed'}
   }
  }
  'Explorer'{
   if([int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuild -lt 22621){throw 'Requires Windows 11 22H2 or newer'}
   Invoke-YaroPolicyChange 'Explorer' $explorerPolicy 'DisableGraphRecentItems' 1
  }
  'Search'{
   Invoke-YaroPolicyChange 'Search' $searchPolicy 'AllowSearchToUseLocation' 0
  }
  'Pagefile'{
   $changed=Invoke-YaroChange Pagefile 'auto' {
    if((Get-CimInstance Win32_ComputerSystem).AutomaticManagedPagefile){'auto'}
    else{
     $files=@((Get-ItemProperty $mm).PagingFiles)
     if($files.Count -ne 1 -or $files[0] -notmatch '^[A-Z]:\\pagefile\.sys \d+ \d+$'){throw 'Custom paging layout preserved'}
     $files[0]
    }
   } {
    param($v)
    if($v -ne 'auto' -and ($v -notmatch '^[A-Z]:\\pagefile\.sys \d+ \d+$' -or !(Test-Path $v.Substring(0,3)))){throw 'Original paging drive unavailable'}
    try{
     Get-CimInstance Win32_ComputerSystem | Set-CimInstance -Property @{AutomaticManagedPagefile=($v -eq 'auto')}
     if($v -ne 'auto'){Set-ItemProperty $mm -Name PagingFiles -Value ([string[]]@($v)) -Type MultiString}
    }catch{Get-CimInstance Win32_ComputerSystem | Set-CimInstance -Property @{AutomaticManagedPagefile=$true};throw}
   }
   if($changed){Write-Host 'Restart Windows after changing paging.'}
  }
  'Boot'{
   try{$bv=Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop}catch{throw 'Cannot verify BitLocker status. BCD preserved.'}
   if($bv.VolumeStatus -ne 'FullyDecrypted' -or $bv.ProtectionStatus -ne 'Off'){throw 'Encrypted or unknown volume. BCD preserved.'}
   if($Mode -eq 'Apply' -and (Get-YaroTimeout) -lt 5){Write-Host 'Boot timeout already <= 5 s';return}
   $null=Invoke-YaroChange Boot 5 {Get-YaroTimeout} {
    param($v)
    bcdedit.exe /timeout ([int]$v) *> $null
    if($LASTEXITCODE){throw 'BCD update failed'}
   }
  }
  {$_ -in 'Ethernet','RSS'}{
   $a=@(Get-YaroWired | Where-Object ifIndex -eq $InterfaceIndex)
   if($a.Count -ne 1){throw 'Specify a physical Ethernet -InterfaceIndex from Audit'}
   $a=$a[0]
   $props=$a | Get-NetAdapterAdvancedProperty -AllProperties
   $keys=@($props | Where-Object RegistryKeyword -in '*EEE','EEE','AdvancedEEE','GreenEthernet' | Select-Object -ExpandProperty RegistryKeyword)
   $value=0
   if($option -eq 'RSS'){
    $keys=@('*RssBaseProcNumber')
    if($Mode -eq 'Apply'){
     $r=$a | Get-NetAdapterRss
     $rssKey="RSS-$($a.InterfaceGuid)-*RssBaseProcNumber"
     $savedRss=if(Test-Path $root){(Get-Item $root).GetValue($rssKey)}
     if($savedRss){
      $value=($savedRss | ConvertFrom-Json).After
     }else{
      $value=Get-YaroBase $r
      if(!$value -or $r.BaseProcessorNumber -ne 0){throw 'No suitable RSS change for this adapter'}
     }
    }
   }
   if(!$keys.Count){throw 'No recognized EEE settings'}
   $changed=$false
   foreach($keyword in $keys){
    $key="$option-$($a.InterfaceGuid)-$keyword"
    $didChange=Invoke-YaroChange $key $value {
     $prop=$a | Get-NetAdapterAdvancedProperty -AllProperties | Where-Object RegistryKeyword -eq $keyword
     if(!$prop -and $option -eq 'RSS'){'absent'}
     elseif(!$prop -or $prop.RegistryValue.Count -ne 1){throw "Unsupported $keyword"}
     else{
      if($option -eq 'Ethernet' -and ($prop.RegistryValue[0] -notin '0','1' -or $prop.ValidRegistryValues -notcontains '0')){throw "Unknown values for $keyword"}
      [string]$prop.RegistryValue[0]
     }
    } {
     param($v)
     if($option -eq 'RSS'){
      if($v -eq 'absent'){
       $p=$a | Get-NetAdapterAdvancedProperty -AllProperties | Where-Object RegistryKeyword -eq $keyword
       if($p){$p | Remove-NetAdapterAdvancedProperty -NoRestart -Confirm:$false}
      }else{$a | Set-NetAdapterRss -BaseProcessorNumber ([int]$v) -NoRestart}
     }else{
      $p=$a | Get-NetAdapterAdvancedProperty -AllProperties | Where-Object RegistryKeyword -eq $keyword
      $p | Set-NetAdapterAdvancedProperty -RegistryValue ([string[]]@($v)) -NoRestart
     }
    }
    if($didChange){$changed=$true}
   }
   if($changed){Write-Host 'Restart Windows to reload network settings.'}
  }
 }
}
if($Mode -eq 'Audit'){Show-YaroAudit;return}
if(!$Feature){throw 'Select at least one -Feature'}
if(![Environment]::Is64BitProcess -or !([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrator')){throw 'Use elevated 64-bit PowerShell'}
foreach($item in $Feature){Invoke-YaroOption $item}
