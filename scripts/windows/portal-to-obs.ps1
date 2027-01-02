<#
.SYNOPSIS
  Mirrors the PlayStation Portal's screen into OBS (scrcpy -> OBS "Window Capture").
.DESCRIPTION
  The Portal's USB-C port cannot act as a display/video source (no DisplayPort alt-mode sink, no UVC
  gadget in the Q-HEN kernel), so the Portal screen is mirrored to the PC with scrcpy (adb-based, no
  root, nothing installed on the Portal) and OBS captures the scrcpy window.

  One-time install:  winget install Genymobile.scrcpy

  Then:
    1. run this script  ->  a window titled "Portal" (1920x1080@60) shows the Portal's screen
    2. OBS -> Sources -> + -> Window Capture -> window "Portal"
       Capture method: "Windows 10 (1903 and up)"  (WGC)
    3. optional audio: OBS -> Sources -> + -> Application Audio Capture (BETA) -> scrcpy.exe

  Needs adb: Developer options -> USB debugging ON, Quick Settings "USB Hub" tile -> USB-C, accept the
  RSA prompt. NOTE: the USB-C tile turns the built-in DualSense off (it needs host mode) - use a
  Bluetooth gamepad, or use -Wifi, which keeps the DualSense tile (run `adb tcpip 5555` once first).

  DRM-protected video (Netflix, Disney+, ...) mirrors black - Widevine L3 only. Everything else
  (PPSSPP, launcher, PS Remote Play UI) captures fine.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\portal-to-obs.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\portal-to-obs.ps1 -Wifi -Serial <PORTAL_IP>:5555
#>
[CmdletBinding()]
param(
    # adb serial of the Portal; over Wi-Fi use <PORTAL_IP>:5555
    [string]$Serial,
    # connect over Wi-Fi adb (`adb connect`) instead of USB
    [switch]$Wifi,
    # do not stream the Portal's audio to the PC
    [switch]$NoAudio,
    # keep the mirror window always on top
    [switch]$OnTop,
    # do NOT wake the Portal / keep its screen on (default: --stay-awake --keep-active + wake)
    [switch]$AllowSleep,
    # Portal panel is 1920x1080 -> 1:1 by default
    [int]$MaxSize = 1920,
    [int]$MaxFps = 60,
    [string]$BitRate = '8M',
    [string]$VideoCodec = 'h264',   # h264 is the safe default; 'h265' is smaller if the encoder allows
    [string]$WindowTitle = 'Portal'
)

$cfg = Join-Path $PSScriptRoot 'config.ps1'
if (Test-Path $cfg) { . $cfg }
if (-not $env:ADB) { $env:ADB = 'adb' }
$adb = $env:ADB
$ErrorActionPreference = 'Continue'   # adb writes progress to stderr -> would become a NativeCommandError

function Find-Scrcpy {
    if ($env:SCRCPY -and (Test-Path $env:SCRCPY)) { return $env:SCRCPY }
    $cmd = Get-Command scrcpy.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($c in @((Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\scrcpy.exe'),
                     (Join-Path $env:ProgramFiles 'scrcpy\scrcpy.exe'))) {
        if (Test-Path $c) { return $c }
    }
    $pkg = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages') -Recurse -Filter 'scrcpy.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pkg) { return $pkg.FullName }
    return $null
}

# --- 1. which device? ----------------------------------------------------------------------
if ($Wifi) {
    if (-not $Serial -and $env:PORTAL_IP) { $Serial = "$($env:PORTAL_IP):5555" }
    if (-not $Serial) { "Wifi needs -Serial <PORTAL_IP>:5555 (or PORTAL_IP in config.ps1 / the env)."; exit 1 }
    "connecting $Serial ..."
    (& $adb connect $Serial 2>$null | ForEach-Object { "  $_" })
    Start-Sleep -Milliseconds 800
} elseif (-not $Serial) {
    $Serial = @(& $adb devices 2>$null | Where-Object { $_ -match "`tdevice$" } | ForEach-Object { ($_ -split "`t")[0] }) | Select-Object -First 1
}
if (-not $Serial) {
    "No adb device. On the Portal: Developer options -> USB debugging ON, Quick Settings 'USB Hub' tile -> USB-C, accept the RSA prompt."
    "Wi-Fi instead: run 'adb tcpip 5555' once while the DualSense tile is active, then this script with -Wifi."
    exit 1
}
$adbArgs = @('-s', $Serial)
$state = ((& $adb @adbArgs get-state 2>$null) | Out-String).Trim()
if ($state -ne 'device') {
    "Device $Serial is '$state', not 'device'."
    if ($state -eq 'unauthorized') { "Unlock the Portal and tap Allow on 'Allow USB debugging?' (tick 'Always allow from this computer')." }
    exit 1
}
"device: $Serial"

# --- 1b. a sleeping Portal mirrors as a black window -> wake it ----------------------------
if (-not $AllowSleep) {
    & $adb @adbArgs shell input keyevent KEYCODE_WAKEUP 2>$null | Out-Null
    & $adb @adbArgs shell wm dismiss-keyguard 2>$null | Out-Null
}

# --- 2. scrcpy present? --------------------------------------------------------------------
$scrcpy = Find-Scrcpy
if (-not $scrcpy) {
    "scrcpy not found. Install it:  winget install Genymobile.scrcpy   (or set `$env:SCRCPY to scrcpy.exe)"
    exit 1
}

# --- 3. go ---------------------------------------------------------------------------------
$scrcpyArgs = @(
    '--serial', $Serial,
    '--window-title', $WindowTitle,
    '--max-size', "$MaxSize",
    '--max-fps', "$MaxFps",
    '--video-codec', $VideoCodec,
    '--video-bit-rate', $BitRate
)
if ($NoAudio) { $scrcpyArgs += '--no-audio' }
else          { $scrcpyArgs += @('--audio-codec', 'opus', '--audio-bit-rate', '128K') }
if ($OnTop)   { $scrcpyArgs += '--always-on-top' }
if (-not $AllowSleep) { $scrcpyArgs += @('--stay-awake', '--keep-active') }   # else the Portal sleeps -> black frame

""
"scrcpy  : $scrcpy"
"mirror  : window '$WindowTitle'  ${MaxSize}px @ ${MaxFps}fps, $VideoCodec $BitRate, audio $(if ($NoAudio) { 'off' } else { 'opus 128K' })"
""
"OBS:     Sources -> + -> Window Capture -> window '$WindowTitle'"
"         Capture method: Windows 10 (1903 and up)   [WGC]"
if (-not $NoAudio) { "Audio:   Sources -> + -> Application Audio Capture (BETA) -> scrcpy.exe" }
"DRM:     Netflix/Disney+ etc. mirror black (Widevine L3 only)."
""

# --- 4. launch, then make sure the mirror window is not minimized ----------------------------
# SDL inherits the startup show-state, so if this console was started minimized the mirror window
# comes up minimized too - and a minimized window captures as pure BLACK in OBS (WGC/BitBlt).
$proc = Start-Process -FilePath $scrcpy -ArgumentList $scrcpyArgs -WindowStyle Normal -PassThru
if (-not ('QhenWin' -as [type])) {
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public class QhenWin {
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
}
'@
}
$deadline = (Get-Date).AddSeconds(20)
$restored = $false
while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 400
    $w = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
    if (-not $w) { break }
    if ($w.MainWindowHandle -ne 0) {
        if ([QhenWin]::IsIconic($w.MainWindowHandle)) { [void][QhenWin]::ShowWindow($w.MainWindowHandle, 9); $restored = $true; Start-Sleep -Milliseconds 500 }
        break
    }
}
"scrcpy started (pid $($proc.Id))$(if ($restored) { ' - window was minimized and has been restored (a minimized window captures BLACK)' })"
""
"Stop the mirror: close the '$WindowTitle' window, or:  taskkill /im scrcpy.exe"
"Black frame? 1) the Portal screen slept -> this script wakes it and passes --stay-awake --keep-active;"
"             2) the scrcpy window is minimized;  3) re-run obs-add-portal-source.ps1 to rebind OBS."

