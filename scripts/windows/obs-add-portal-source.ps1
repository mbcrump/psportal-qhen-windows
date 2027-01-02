<#
.SYNOPSIS
  Adds the scrcpy mirror window as an OBS "Window Capture" source (obs-websocket v5 automation).
.DESCRIPTION
  Optional convenience for docs/PORTAL-TO-OBS.md: instead of clicking Sources -> + -> Window Capture,
  this connects to OBS's built-in WebSocket server and creates the source for you.

  One-time in OBS: Tools -> WebSocket Server Settings -> tick "Enable WebSocket server"
  (applies immediately - no restart needed). The port/password are read from
  %APPDATA%\obs-studio\plugin_config\obs-websocket\config.json, so nothing has to be typed here.

  Start the mirror first (scripts\windows\portal-to-obs.ps1) so the window exists, then run this.
  It binds window "<WindowTitle>:SDL_app:scrcpy.exe" with capture method 2 = Windows 10 (1903+) WGC
  and puts the source into the current program scene.

  If the source shows "window not found", the title/class did not match - in OBS open the source
  properties and pick the window from the dropdown.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\obs-add-portal-source.ps1
#>
[CmdletBinding()]
param(
    [string]$WindowTitle = 'Portal',
    [string]$InputName = 'Portal (scrcpy)',
    [int]$Port = 0,
    [string]$Password
)
$ErrorActionPreference = 'Stop'

$cfgPath = Join-Path $env:APPDATA 'obs-studio\plugin_config\obs-websocket\config.json'
if (-not (Test-Path $cfgPath)) { "OBS websocket config not found: $cfgPath"; exit 1 }
$obsCfg = Get-Content -Raw $cfgPath | ConvertFrom-Json
if (-not $Port)     { $Port = if ($obsCfg.server_port) { [int]$obsCfg.server_port } else { 4455 } }
if (-not $Password) { $Password = $obsCfg.server_password }
if (-not $obsCfg.server_enabled) {
    "OBS WebSocket server is DISABLED."
    "In OBS: Tools -> WebSocket Server Settings -> tick 'Enable WebSocket server' (no restart needed),"
    "then run this script again.  (Manual alternative: Sources -> + -> Window Capture -> '$WindowTitle')"
    exit 1
}
if (-not (Get-Process scrcpy -ErrorAction SilentlyContinue)) {
    "No scrcpy.exe running - start the mirror first:"
    "  powershell -ExecutionPolicy Bypass -File scripts\windows\portal-to-obs.ps1"
    exit 1
}

# --- connect -------------------------------------------------------------------------------
$ws = [System.Net.WebSockets.ClientWebSocket]::new()
$ct = [System.Threading.CancellationToken]::None
try { $ws.ConnectAsync([Uri]"ws://127.0.0.1:$Port", $ct).Wait(5000) | Out-Null }
catch { "Could not connect to ws://127.0.0.1:$Port - is the WebSocket server enabled in OBS?"; exit 1 }
if ($ws.State -ne 'Open') { "WebSocket handshake failed (state: $($ws.State))"; exit 1 }

function Receive-Json {
    $buf = New-Object byte[] 262144
    $sb = New-Object System.Text.StringBuilder
    do {
        $seg = [System.ArraySegment[byte]]::new($buf)
        $task = $ws.ReceiveAsync($seg, $ct); $task.Wait(10000) | Out-Null
        $res = $task.Result
        [void]$sb.Append([Text.Encoding]::UTF8.GetString($buf, 0, $res.Count))
    } while (-not $res.EndOfMessage)
    return ($sb.ToString() | ConvertFrom-Json)
}
function Send-Json($obj) {
    $bytes = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 10 -Compress))
    $seg = [System.ArraySegment[byte]]::new($bytes)
    $ws.SendAsync($seg, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $ct).Wait(10000) | Out-Null
}

# --- obs-websocket v5 handshake (Hello -> Identify -> Identified) ---------------------------
$hello = Receive-Json
if ($hello.op -ne 0) { "Unexpected first message from OBS (op=$($hello.op))"; exit 1 }
$identify = @{ op = 1; d = @{ rpcVersion = 1; eventSubscriptions = 0 } }
if ($hello.d.authentication) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $secret = [Convert]::ToBase64String($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([string]$Password + [string]$hello.d.authentication.salt)))
    $auth   = [Convert]::ToBase64String($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($secret + [string]$hello.d.authentication.challenge)))
    $identify.d.authentication = $auth
}
Send-Json $identify
$identified = Receive-Json
if ($identified.op -ne 2) { "OBS rejected the identify (op=$($identified.op)) - check the WebSocket password."; exit 1 }
"connected: obs-websocket rpc v$($identified.d.negotiatedRpcVersion)"

$script:reqId = 0
function ObsRequest([string]$Type, $Data) {
    $script:reqId++
    $id = "r$($script:reqId)"
    $msg = @{ op = 6; d = @{ requestType = $Type; requestId = $id } }
    if ($Data) { $msg.d.requestData = $Data }
    Send-Json $msg
    while ($true) {
        $resp = Receive-Json
        if ($resp.op -eq 7 -and $resp.d.requestId -eq $id) { return $resp.d }
    }
}

# --- create (or update) the Window Capture source ------------------------------------------
$scene  = (ObsRequest 'GetCurrentProgramScene' $null).responseData.currentProgramSceneName
$window = "${WindowTitle}:SDL_app:scrcpy.exe"
$settings = @{ window = $window; method = '2'; cursor = $false }
"scene : $scene"
"window: $window  (method 2 = Windows 10 1903+ WGC)"

$inputs = (ObsRequest 'GetInputList' $null).responseData.inputs
$exists = @($inputs | Where-Object { $_.inputName -eq $InputName }).Count -gt 0

if ($exists) {
    # Clear the window first: OBS skips a settings update whose window/method did not change, so a
    # restarted scrcpy (new HWND) would otherwise stay black on the stale handle.
    [void](ObsRequest 'SetInputSettings' @{ inputName = $InputName; inputSettings = @{ window = ''; method = '2' }; overlay = $true })
    Start-Sleep -Milliseconds 300
    $r = ObsRequest 'SetInputSettings' @{ inputName = $InputName; inputSettings = $settings; overlay = $true }
    if (-not $r.requestStatus.result) { "SetInputSettings failed: $($r.requestStatus | ConvertTo-Json -Compress)"; exit 1 }
    $item = ObsRequest 'GetSceneItemId' @{ sceneName = $scene; sourceName = $InputName }
    if (-not $item.requestStatus.result) {
        $r2 = ObsRequest 'CreateSceneItem' @{ sceneName = $scene; sourceName = $InputName; sceneItemEnabled = $true }
        if ($r2.requestStatus.result) { "source '$InputName' re-added to scene '$scene'" }
    }
    "updated existing source '$InputName'"
} else {
    $r = ObsRequest 'CreateInput' @{ sceneName = $scene; inputName = $InputName; inputKind = 'window_capture'; inputSettings = $settings; sceneItemEnabled = $true }
    if (-not $r.requestStatus.result) { "CreateInput failed: $($r.requestStatus | ConvertTo-Json -Compress)"; exit 1 }
    "created source '$InputName' in scene '$scene'"
}

$ws.CloseAsync([System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure, 'done', $ct).Wait(2000) | Out-Null
""
"Done. If OBS shows 'window not found', the title/class did not match - open the source's properties"
"and pick the scrcpy window from the dropdown.  Audio: + -> Application Audio Capture (BETA) -> scrcpy.exe"
