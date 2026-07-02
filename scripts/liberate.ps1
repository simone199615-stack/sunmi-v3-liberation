<#
  SUNMI V3 Liberation - no-root neutralization (Windows PowerShell)
  Kills the trial timer, debloats, and neutralizes the leftover MDM/Device Owner.
  NON-DESTRUCTIVE and REVERSIBLE (restore.sh). No root, no unlock, no flashing.
  Use only on hardware you legally own. See README.md.
#>

$KeepHardware = $true

$Bloat = @(
  'com.sunmi.factory.tool','com.sunmi.cit','com.sunmi.instruction','com.sunmi.toolbox',
  'com.sunmi.usercenter','com.sunmi.agreement','com.sunmi.ota','sunmi.remotemanager',
  'com.sunmi.monitor','com.sunmi.dataService','com.sunmi.tmservice','woyou.market',
  'com.sunmi.printer.firmware','com.sunmi.adb'
)
$Hardware  = @('com.sunmi.scanner','com.sunmi.pay.hardware_v3')
$Welcome   = 'com.sunmi.welcome'
$Mdm       = 'com.sunmi.remotecontrol.pro'
$FleetApps = @('com.deliveroo.rom')

function Find-Adb {
  $c = Get-Command adb -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  foreach ($p in @(
    "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe",
    "$env:ProgramFiles\Android\platform-tools\adb.exe",
    "C:\platform-tools\adb.exe")) { if (Test-Path $p) { return $p } }
  return $null
}
$Adb = Find-Adb
if (-not $Adb) { Write-Host "adb not found. Install Android platform-tools." -ForegroundColor Red; exit 1 }

function Pkg-Installed($p) { (& $Adb shell "pm list packages" 2>$null) -match "package:$([regex]::Escape($p))(\r?)$" }
function Ok($m)   { Write-Host "  [OK]   $m" -ForegroundColor Green }
function Skip($m) { Write-Host "  [--]   $m" -ForegroundColor Yellow }
function Err($m)  { Write-Host "  [XX]   $m" -ForegroundColor Red }

Write-Host "`nSUNMI V3 Liberation - no-root neutralization`n" -ForegroundColor Cyan
$devs = (& $Adb devices) | Select-String "device$"
if ($devs.Count -eq 0) { Err "No authorized device (enable USB debugging, accept RSA prompt)."; & $Adb devices; exit 1 }
if ($devs.Count -gt 1) { Err "More than one device connected. Connect only the V3."; exit 1 }
$model = (& $Adb shell getprop ro.product.model).Trim()
Ok "Device connected: $model"

$ans = Read-Host "This disables the trial timer, removes bloat, neutralizes the MDM (reversible, no flashing). Proceed? [y/N]"
if ($ans -notmatch '^(y|yes)$') { Write-Host "Aborted."; exit 0 }

Write-Host "`n1/4  Disabling the experience/trial timer ($Welcome)" -ForegroundColor White
if (Pkg-Installed $Welcome) {
  & $Adb shell "appops set $Welcome SYSTEM_ALERT_WINDOW ignore" 2>$null | Out-Null; Ok "Overlay permission revoked"
  $o = (& $Adb shell "pm disable-user --user 0 $Welcome" 2>&1).Trim()
  if ($o -match 'disabled-user') { Ok "$Welcome disabled" } else { Skip $o }
  & $Adb shell "am force-stop $Welcome" 2>$null | Out-Null
} else { Skip "$Welcome not present" }

Write-Host "`n2/4  Removing bloat (reversible with restore.sh)" -ForegroundColor White
$list = $Bloat; if (-not $KeepHardware) { $list += $Hardware }
foreach ($p in $list) {
  if (-not (Pkg-Installed $p)) { Skip "$p (already gone)"; continue }
  $o = (& $Adb shell "pm uninstall --user 0 $p" 2>&1).Trim()
  if ($o -match 'Success') { Ok "removed $p" }
  elseif ($o -match 'OWNER_BLOCKED') { Err "$p blocked by Device Owner (needs root)" }
  else { Skip "$p -> $o" }
}
if ($KeepHardware) { Skip "Kept hardware (printer/scanner/payment). Set `$KeepHardware=`$false to remove." }

Write-Host "`n3/4  Neutralizing ex-fleet app(s)" -ForegroundColor White
foreach ($p in $FleetApps) {
  if (-not (Pkg-Installed $p)) { Skip "$p not present"; continue }
  $o = (& $Adb shell "pm uninstall --user 0 $p" 2>&1).Trim()
  if ($o -match 'Success') { Ok "removed $p" }
  else {
    & $Adb shell "pm disable-user --user 0 $p" 2>$null | Out-Null
    & $Adb shell "pm suspend $p" 2>$null | Out-Null
    & $Adb shell "am force-stop $p" 2>$null | Out-Null
    Ok "$p uninstall blocked by DO -> disabled + suspended"
  }
}

Write-Host "`n4/4  Restricting the MDM ($Mdm)" -ForegroundColor White
if (Pkg-Installed $Mdm) {
  $uidLine = (& $Adb shell "dumpsys package $Mdm" 2>$null | Select-String -Pattern 'userId=' | Select-Object -First 1)
  if ($uidLine -match 'userId=(\d+)') {
    & $Adb shell "cmd netpolicy add restrict-background-blacklist $($Matches[1])" 2>$null | Out-Null
    Ok "Background data restricted for uid $($Matches[1]) (metered only)"
  }
  & $Adb shell "cmd appops set $Mdm RUN_ANY_IN_BACKGROUND ignore" 2>$null | Out-Null
  & $Adb shell "am force-stop $Mdm" 2>$null | Out-Null
  Err "MDM is the Device Owner - it CANNOT be removed without root."
} else { Skip "$Mdm not present (unusual)" }

Write-Host "`nDone." -ForegroundColor Cyan
Write-Host @"
To fully stop the MDM from phoning home (can't be removed without root):
  A) Install NetGuard, block com.sunmi.remotecontrol.pro (+ com.sunmi.welcome),
     set it as Always-on VPN + "Block connections without VPN".
  B) Block *.sunmi.com on your router.
See docs/FINDINGS.md for details and the root roadmap.
"@
