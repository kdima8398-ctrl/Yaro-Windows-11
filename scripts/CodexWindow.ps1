# Minimize only packaged Codex in this session. No elevation required.
[CmdletBinding()]
param([ValidateSet('Check','Minimize','Restore')][string]$Action='Check')
$ErrorActionPreference='Stop'
if(!('YaroCodexWindow' -as [type])){
 Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class YaroCodexWindow {
 [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int cmd);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
}
"@
}
$session=(Get-Process -Id $PID).SessionId
$windows=@(Get-Process -Name ChatGPT -ErrorAction SilentlyContinue | Where-Object {
 $_.SessionId -eq $session -and $_.MainWindowHandle -ne 0 -and
 $_.Path -like "$env:ProgramFiles\WindowsApps\OpenAI.Codex_*\app\ChatGPT.exe" -and
 [YaroCodexWindow]::IsWindowVisible($_.MainWindowHandle)
})
if(!$windows.Count){ Write-Output 'No visible Codex window in this session.';return }
if($windows.Count -ne 1){throw 'Multiple Codex windows found. Minimize them manually.'}
$w=$windows[0]
$h=$w.MainWindowHandle
function Set-CodexVisibility([bool]$minimized){
 $id=[uint32]0
 $null=[YaroCodexWindow]::GetWindowThreadProcessId($h,[ref]$id)
 if($id -ne $w.Id -or $w.HasExited){throw 'Window no longer belongs to Codex.'}
 if([YaroCodexWindow]::IsIconic($h) -eq $minimized){return}
 $cmd=if($minimized){7}else{9}
 if(![YaroCodexWindow]::ShowWindowAsync($h,$cmd)){throw 'Windows rejected the request.'}
 for($attempt=0;$attempt -lt 30;$attempt++){
  Start-Sleep -Milliseconds 50
  if([YaroCodexWindow]::IsIconic($h) -eq $minimized){return}
 }
 throw 'Timed out waiting for window state.'
}
switch($Action){
 'Minimize'{Set-CodexVisibility $true}
 'Restore'{Set-CodexVisibility $false}
}
"Codex PID=$($w.Id) minimized=$([YaroCodexWindow]::IsIconic($h)) maximized=$([YaroCodexWindow]::IsZoomed($h))"
