<#
.SYNOPSIS
  Turn PPSSPP's on-screen touch overlay OFF so the controller is used, and restart PPSSPP.
.DESCRIPTION
  Writes [Control] ShowTouchControls = False into /sdcard/PSP/SYSTEM/ppsspp.ini (the same switch as
  PPSSPP -> Settings -> Controls -> "On-screen touch controls"; a partial ini is fine).
  The built-in DualSense only reaches Android when the Portal's Quick Settings "USB Hub" tile is set
  to DualSense (USB-C mode powers the built-in pad / PS Link hub off and exposes adb instead).
  USB adb must be connected: Developer options -> USB debugging, USB Hub tile -> USB-C, allow RSA.
#>
$cfg = Join-Path $PSScriptRoot 'config.ps1'
if (Test-Path $cfg) { . $cfg }
if (-not $env:ADB) { $env:ADB = 'adb' }
$adb = $env:ADB
$ErrorActionPreference = 'Continue'

$ini = Join-Path $env:TEMP 'ppsspp.ini'
"[Control]`r`nShowTouchControls = False`r`n" | Set-Content -LiteralPath $ini -Encoding ascii

& $adb shell am force-stop org.ppsspp.ppsspp 2>$null | Out-Null
& $adb shell mkdir -p /sdcard/PSP/SYSTEM 2>$null | Out-Null
& $adb push $ini /sdcard/PSP/SYSTEM/ppsspp.ini 2>$null | Out-Null
"--- on-device ini:"
& $adb shell cat /sdcard/PSP/SYSTEM/ppsspp.ini 2>$null
& $adb shell am start -n org.ppsspp.ppsspp/.PpssppActivity 2>$null | Out-Null
"PPSSPP restarted with the touch overlay disabled."
"Reminder: set Quick Settings -> USB Hub tile back to DualSense for the built-in controller."
