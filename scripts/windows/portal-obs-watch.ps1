<#
.SYNOPSIS
  Keeps the Portal -> OBS mirror alive across USB unplug / replug.
.DESCRIPTION
  scrcpy does not reconnect. When the cable is pulled the mirror window disappears (the process often
  lingers with no window at all: MainWindowHandle=0), OBS is left with a black source, and replugging
  the cable alone does NOT bring it back - which looks exactly like "my OBS source is gone".

  This watcher polls adb every few seconds and:
    * kills any window-less leftover scrcpy and relaunches scripts\windows\portal-to-obs.ps1 as soon
      as a Portal is available on adb again (wake, --stay-awake, un-minimize all come with it)
    * then checks the OBS source with scripts\windows\obs-verify-portal.ps1 and, only if OBS is black
      or the source is missing, re-registers it via scripts\windows\obs-add-portal-source.ps1
      (skipped quietly when OBS's WebSocket server is off)

  Leave it running while you stream. Ctrl+C / closing this window stops the watching; the mirror that
  is already running keeps running (stop that with: taskkill /im scrcpy.exe).
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\portal-obs-watch.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\portal-obs-watch.ps1 -Wifi -IntervalSec 3
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\portal-obs-watch.ps1 -Once
#>
[CmdletBinding()]
param(
    [int]$IntervalSec = 4,
    # Wi-Fi adb instead of USB (keeps the DualSense tile)
    [switch]$Wifi,
    # adb serial, e.g. <PORTAL_IP>:5555 for -Wifi
    [string]$Serial,
    # do not stream the Portal's audio
    [switch]$NoAudio,
    # single pass, then exit (for testing / Task Scheduler)
    [switch]$Once,
    [string]$WindowTitle = 'Portal',
    [string]$InputName = 'Portal (scrcpy)'
)
$cfg = Join-Path $PSScriptRoot 'config.ps1'
if (Test-Path $cfg) { . $cfg }
if (-not $env:ADB) { $env:ADB = 'adb' }
$adb = $env:ADB
$ErrorActionPreference = 'Continue'

$toObs  = Join-Path $PSScriptRoot 'portal-to-obs.ps1'
$addSrc = Join-Path $PSScriptRoot 'obs-add-portal-source.ps1'
$verify = Join-Path $PSScriptRoot 'obs-verify-portal.ps1'
$obsCfgPath = Join-Path $env:APPDATA 'obs-studio\plugin_config\obs-websocket\config.json'

function Get-Stamp { (Get-Date).ToString('HH:mm:ss') }
function Get-Devices { @(& $adb devices 2>$null | Where-Object { $_ -match "`tdevice$" } | ForEach-Object { ($_ -split "`t")[0] }) }
function Get-Mirror {
    Get-Process scrcpy -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
}
function Test-ObsSocket {
    if (-not (Test-Path $obsCfgPath)) { return $false }
    try { (Get-Content -Raw $obsCfgPath | ConvertFrom-Json).server_enabled -eq $true } catch { return $false }
}
function Invoke-Ps([string]$File, [string[]]$Extra) {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $File) + $Extra
    & powershell @a 2>$null | Out-Null
    return $LASTEXITCODE
}

"[$((Get-Stamp))] watching adb every ${IntervalSec}s - Ctrl+C to stop (the running mirror is left alone)"
$wasUp = $null
while ($true) {
    $devices = Get-Devices
    if ($devices.Count -gt 0) {
        if (-not (Get-Mirror)) {
            Get-Process scrcpy -ErrorAction SilentlyContinue | ForEach-Object {
                "[$((Get-Stamp))] killing leftover scrcpy pid=$($_.Id) (no window)"; Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
            }
            $extra = @('-WindowTitle', $WindowTitle)
            if ($Wifi)    { $extra += '-Wifi' }
            if ($Serial)  { $extra += @('-Serial', $Serial) }
            if ($NoAudio) { $extra += '-NoAudio' }
            # portal-to-obs.ps1 blocks on scrcpy, so start it detached
            $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $toObs) + $extra
            Start-Process -FilePath 'powershell' -ArgumentList $a -WindowStyle Minimized | Out-Null
            $deadline = (Get-Date).AddSeconds(25)
            while ((Get-Date) -lt $deadline -and -not (Get-Mirror)) { Start-Sleep -Milliseconds 700 }
            $m = Get-Mirror
            if ($m) {
                "[$((Get-Stamp))] mirror relaunched (scrcpy pid=$($m.Id), window '$WindowTitle')"
                if (Test-ObsSocket) {
                    $rc = Invoke-Ps $verify @('-NoDevice', '-InputName', $InputName)
                    if ($rc -eq 0) {
                        "[$((Get-Stamp))] OBS is already capturing it"
                    } else {
                        [void](Invoke-Ps $addSrc @('-WindowTitle', $WindowTitle, '-InputName', $InputName))
                        "[$((Get-Stamp))] OBS was black/missing -> source '$InputName' re-registered"
                    }
                } else {
                    "[$((Get-Stamp))] OBS WebSocket server is off - not touching OBS (window '$WindowTitle' is back, pick it if needed)"
                }
            } else {
                "[$((Get-Stamp))] mirror did not come up within 25s - will retry"
            }
        }
        if ($wasUp -ne $true) { "[$((Get-Stamp))] Portal on adb: $($devices -join ', ')" }
        $wasUp = $true
    } else {
        if ($wasUp -ne $false) { "[$((Get-Stamp))] no Portal on adb - waiting (replug the cable / accept the RSA prompt)" }
        $wasUp = $false
    }
    if ($Once) { break }
    Start-Sleep -Seconds $IntervalSec
}
