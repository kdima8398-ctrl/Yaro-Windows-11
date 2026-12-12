# Read-only check of the installation media against this checkout.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$MediaRoot)
$ErrorActionPreference = 'Stop'
$root = Get-Item -LiteralPath $MediaRoot
if (!$root.PSIsContainer -or $root.PSProvider.Name -ne 'FileSystem') {
  throw 'Pass the root folder of the Windows installation media.'
}
foreach ($name in 'setup.exe','sources\boot.wim','autounattend.xml') {
  if (!(Test-Path -LiteralPath (Join-Path $root.FullName $name) -PathType Leaf)) {
    throw "Missing $name on the installation media."
  }
}
$expected = (Get-FileHash -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'autounattend.xml') -Algorithm SHA256).Hash
$actual = (Get-FileHash -LiteralPath (Join-Path $root.FullName 'autounattend.xml') -Algorithm SHA256).Hash
if ($actual -ne $expected) {
  throw 'USB autounattend.xml differs from this checkout. Review customizations before copying the current file.'
}
$conflicts = @('unattend.xml')
foreach ($dir in 'sources','sources\$OEM$\$$\Panther','sources\$OEM$\$$\Panther\Unattend','sources\$OEM$\$$\System32\Sysprep') {
  foreach ($name in 'unattend.xml','autounattend.xml') { $conflicts += Join-Path $dir $name }
}
foreach ($path in $conflicts) {
  if (Test-Path -LiteralPath (Join-Path $root.FullName $path) -PathType Leaf) {
    throw "Possible conflicting answer file: $path. Review the USB creation options."
  }
}
"OK: matching Yaro autounattend.xml ($actual). No conflicts in checked USB paths."
'This check does not inspect the WIM, other disks, provisioning packages or firmware boot order.'
