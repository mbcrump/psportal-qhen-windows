<#
.SYNOPSIS
  Copy the Q-HEN GSI OTA from the WSL repo to Windows and sideload it with Windows adb.exe.
.NOTES
  USB is invisible inside WSL, so the recovery sideload must run on Windows.
  On the Portal: power off -> hold Volume Up + Power -> recovery -> "Apply update from ADB".
  `adb devices` must show:  <serial>   sideload   product:bengal_515 model:Bengal_for_arm64
  Expect "sideload exit=0"; then pick "Reboot system now" on the Portal.
#>
$cfg = Join-Path $PSScriptRoot 'config.ps1'
if (Test-Path $cfg) { . $cfg }
if (-not $env:ADB) { $env:ADB = 'adb' }

$distro  = if ($env:WSL_DISTRO) { $env:WSL_DISTRO } else { 'Ubuntu-24.04' }
$wuser   = if ($env:WSL_USER)   { $env:WSL_USER }   else { $env:USERNAME }
$zipName = 'PS_Portal_remote_player_8.0.0_gsi.zip'

$src = "\\wsl.localhost\$distro\home\$wuser\Q-HEN\$zipName"
$dst = Join-Path $env:USERPROFILE $zipName
if (-not (Test-Path -LiteralPath $src)) { throw "not found: $src (run 12-build-gsi.sh first)" }

"copy $src -> $dst"
Copy-Item -LiteralPath $src -Destination $dst -Force
"copied: $((Get-Item -LiteralPath $dst).Length) bytes"

"--- adb devices:"
& $env:ADB devices -l
"sideload start"
& $env:ADB sideload $dst
"sideload exit=$LASTEXITCODE"
