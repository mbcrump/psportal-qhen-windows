<#
.SYNOPSIS
  Proves OBS is really rendering the Portal mirror, and says which side is at fault when it is black.
.DESCRIPTION
  Companion to portal-to-obs.ps1 / obs-add-portal-source.ps1. Instead of eyeballing OBS, it asks OBS
  for a frame of the source over obs-websocket (GetSourceScreenshot) and measures how much of it is
  non-black, then does the same on the Portal itself (adb screencap) so you can tell the two apart:

    OBS bright ............................... capture works
    OBS black + Portal bright ................ window/minimize/rebind problem on the PC
                                               (scrcpy window minimized, or OBS holding a dead HWND)
    OBS black + Portal black ................. the Portal's screen is asleep -> wake it
                                               (dumpsys power -> mWakefulness=Asleep)

  Needs OBS -> Tools -> WebSocket Server Settings -> Enable WebSocket server (port/password are read
  from OBS's own config.json, nothing to type). Set -NoDevice to skip the adb half.

  Exit code: 0 = OBS is capturing, 1 = black frame or OBS unreachable.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\obs-verify-portal.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\obs-verify-portal.ps1 -InputName 'Portal (scrcpy)' -NoDevice
#>
[CmdletBinding()]
param(
    [string]$InputName = 'Portal (scrcpy)',
    [string]$Serial,
    [int]$Width = 480,
    [int]$Height = 270,
    [switch]$NoDevice,
    [int]$Port = 0,
    [string]$Password
)
$ErrorActionPreference = 'Continue'   # adb writes progress to stderr -> would become a NativeCommandError
$cfg = Join-Path $PSScriptRoot 'config.ps1'
if (Test-Path $cfg) { . $cfg }
if (-not $env:ADB) { $env:ADB = 'adb' }
$adb = $env:ADB

Add-Type -AssemblyName System.Drawing

function Get-FrameStats([string]$Path) {
    $bmp = New-Object System.Drawing.Bitmap $Path
    $sum = 0; $n = 0; $nb = 0
    $step = [Math]::Max(3, [int]($bmp.Width / 160))   # ~160 samples across, whatever the frame size
    for ($y = 0; $y -lt $bmp.Height; $y += $step) {
        for ($x = 0; $x -lt $bmp.Width; $x += $step) {
            $c = $bmp.GetPixel($x, $y)
            $l = 0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B
            $sum += $l; $n++; if ($l -gt 12) { $nb++ }
        }
    }
    $r = [pscustomobject]@{
        Width     = $bmp.Width
        Height    = $bmp.Height
        Luma      = if ($n) { [math]::Round($sum / $n, 1) } else { 0 }
        NonBlack  = if ($n) { [math]::Round(100 * $nb / $n, 1) } else { 0 }
        KB        = [math]::Round((Get-Item $Path).Length / 1KB, 1)
    }
    $bmp.Dispose()
    return $r
}

# --- OBS half: GetSourceScreenshot over obs-websocket v5 ------------------------------------
$obsCfgPath = Join-Path $env:APPDATA 'obs-studio\plugin_config\obs-websocket\config.json'
if (-not (Test-Path $obsCfgPath)) { "OBS websocket config not found: $obsCfgPath"; exit 1 }
$obsCfg = Get-Content -Raw $obsCfgPath | ConvertFrom-Json
if (-not $Port)     { $Port = if ($obsCfg.server_port) { [int]$obsCfg.server_port } else { 4455 } }
if (-not $Password) { $Password = $obsCfg.server_password }
if (-not $obsCfg.server_enabled) {
    "OBS WebSocket server is DISABLED -> OBS: Tools -> WebSocket Server Settings -> Enable (no restart)"
    exit 1
}

$ct = [System.Threading.CancellationToken]::None
$ws = [System.Net.WebSockets.ClientWebSocket]::new()
try { $ws.ConnectAsync([Uri]"ws://127.0.0.1:$Port", $ct).Wait(5000) | Out-Null }
catch { "Could not connect to ws://127.0.0.1:$Port"; exit 1 }

function Receive-Json {
    $buf = New-Object byte[] 262144
    $sb = New-Object System.Text.StringBuilder
    do {
        $seg = [System.ArraySegment[byte]]::new($buf)
        $t = $ws.ReceiveAsync($seg, $ct); $t.Wait(15000) | Out-Null
        $r = $t.Result
        [void]$sb.Append([Text.Encoding]::UTF8.GetString($buf, 0, $r.Count))
    } while (-not $r.EndOfMessage)
    return ($sb.ToString() | ConvertFrom-Json)
}
function Send-Json($o) {
    $b = [Text.Encoding]::UTF8.GetBytes(($o | ConvertTo-Json -Depth 10 -Compress))
    $ws.SendAsync([System.ArraySegment[byte]]::new($b), [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $ct).Wait(10000) | Out-Null
}

$hello = Receive-Json
$identify = @{ op = 1; d = @{ rpcVersion = 1; eventSubscriptions = 0 } }
if ($hello.d.authentication) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $secret = [Convert]::ToBase64String($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([string]$Password + [string]$hello.d.authentication.salt)))
    $identify.d.authentication = [Convert]::ToBase64String($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($secret + [string]$hello.d.authentication.challenge)))
}
Send-Json $identify
[void](Receive-Json)

# --- grab the frame OBS renders for the source ----------------------------------------------
$rid = 'shot'
Send-Json @{ op = 6; d = @{ requestType = 'GetSourceScreenshot'; requestId = $rid; requestData = @{ sourceName = $InputName; imageFormat = 'png'; imageWidth = $Width; imageHeight = $Height } } }
while ($true) { $resp = Receive-Json; if ($resp.op -eq 7 -and $resp.d.requestId -eq $rid) { break } }
if (-not $resp.d.requestStatus.result) {
    "OBS could not screenshot '$InputName': $($resp.d.requestStatus | ConvertTo-Json -Compress)"
    "-> is that source in the current scene?  scripts\windows\obs-add-portal-source.ps1 creates it"
    exit 1
}
$obsPng = Join-Path $env:TEMP 'obs-portal-shot.png'
[System.IO.File]::WriteAllBytes($obsPng, [Convert]::FromBase64String(($resp.d.responseData.imageData -replace '^data:image/png;base64,', '')))
$obsStats = Get-FrameStats $obsPng
$ws.CloseAsync([System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure, 'bye', $ct).Wait(2000) | Out-Null

"OBS   : '$InputName'  $($obsStats.Width)x$($obsStats.Height)  $($obsStats.KB) KB  mean luma $($obsStats.Luma)/255  non-black $($obsStats.NonBlack)%  [$obsPng]"
$obsOk = $obsStats.NonBlack -gt 2

# --- device half: is the Portal's own framebuffer bright? ------------------------------------
$devStats = $null
if (-not $NoDevice) {
    if (-not $Serial) { $Serial = @(& $adb devices 2>$null | Where-Object { $_ -match "`tdevice$" } | ForEach-Object { ($_ -split "`t")[0] }) | Select-Object -First 1 }
    if ($Serial) {
        & $adb -s $Serial shell screencap -p /sdcard/qhen-shot.png 2>$null | Out-Null
        $devPng = Join-Path $env:TEMP 'portal-device-shot.png'
        & $adb -s $Serial pull /sdcard/qhen-shot.png $devPng 2>$null | Out-Null
        & $adb -s $Serial shell rm -f /sdcard/qhen-shot.png 2>$null | Out-Null
        if (Test-Path $devPng) {
            $devStats = Get-FrameStats $devPng
            "Portal: $Serial  $($devStats.Width)x$($devStats.Height)  $($devStats.KB) KB  mean luma $($devStats.Luma)/255  non-black $($devStats.NonBlack)%  [$devPng]"
        }
    } else {
        "Portal: no adb device (skipped) - USB debugging + Quick Settings 'USB Hub' tile -> USB-C, or adb connect <PORTAL_IP>:5555"
    }
}

# --- verdict ---------------------------------------------------------------------------------
""
if ($obsOk) { "OK: OBS is rendering the mirror - nothing to fix."; exit 0 }
if (-not $devStats) { "OBS frame is BLACK and the device half was skipped - re-run without -NoDevice to see which side is at fault."; exit 1 }
if ($devStats.NonBlack -le 2) {
    "OBS is black AND the Portal's own screen is black/asleep -> wake it:"
    "  adb -s $Serial shell input keyevent KEYCODE_WAKEUP ; adb -s $Serial shell wm dismiss-keyguard"
    "  (portal-to-obs.ps1 already does this and passes --stay-awake --keep-active; check: dumpsys power -> mWakefulness=Asleep)"
    exit 1
}
"OBS is black but the Portal's screen IS showing content -> PC-side problem, in this order:"
"  1. the scrcpy window is minimized (SDL inherits the startup show-state; a minimized window captures"
"     black with WGC and BitBlt) - restore it or relaunch portal-to-obs.ps1 (it launches Normal + un-minimizes)"
"  2. OBS still holds a dead HWND after scrcpy restarted - OBS skips an update whose window/method did not"
"     change:  powershell -File scripts\windows\obs-add-portal-source.ps1   (clears, then re-sets 'window')"
"  3. wrong window bound - source properties: pick the '$InputName' window, capture method WGC"
exit 1
