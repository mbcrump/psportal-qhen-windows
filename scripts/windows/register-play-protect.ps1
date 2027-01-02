<#
.SYNOPSIS
  Fixes "Device isn't Play Protect certified" on the Portal (Android 15 GMS GSI).
.DESCRIPTION
  A GMS GSI on the PlayStation Portal is not OEM-certified, so Play Store / Google sign-in reports
  "Device isn't Play Protect certified". Each install mints its own decimal Google Services Framework
  (GSF) Android ID that has to be registered once at https://www.google.com/android/uncertified/:

    1. run this script: it reads the ID from
       /data/user/0/com.google.android.gms/shared_prefs/Checkin.xml (needs `adb root`), prints it,
       copies it to the clipboard and opens the registration page
    2. paste the ID there and submit
    3. run it again with -Apply: forces a GMS check-in and deletes the pre-registration compliance
       caches so Google's new verdict is picked up immediately (otherwise wait up to ~24 h)
    4. reopen the Play Store

  The exemption survives `fastboot flash system` / slot reflashes, but a factory reset generates a new
  ID that must be registered again.

  adb must be connected (on the GSI: Developer options -> USB debugging ON, Quick Settings
  "USB Hub" tile -> USB-C, accept the RSA prompt; or `adb connect <PORTAL_IP>:5555`).
  `adb root` restarts adbd: over USB it re-enumerates by itself, over Wi-Fi re-run
  `adb connect <PORTAL_IP>:5555` and pass -Serial if several devices are attached.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\register-play-protect.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\register-play-protect.ps1 -Apply -Serial 192.168.1.50:5555
#>
[CmdletBinding()]
param(
    # adb serial, only needed when more than one device is attached (e.g. <PORTAL_IP>:5555)
    [string]$Serial,
    # after registering the ID on the web page: trigger check-in + clear compliance caches
    [switch]$Apply,
    # do not launch the browser
    [switch]$NoBrowser
)

$cfg = Join-Path $PSScriptRoot 'config.ps1'
if (Test-Path $cfg) { . $cfg }
if (-not $env:ADB) { $env:ADB = 'adb' }
$adb = $env:ADB
$ErrorActionPreference = 'Continue'   # adb writes progress to stderr -> would become a NativeCommandError

$adbArgs = @()
if ($Serial) { $adbArgs = @('-s', $Serial) }
$checkin = '/data/user/0/com.google.android.gms/shared_prefs/Checkin.xml'
$page    = 'https://www.google.com/android/uncertified/'

function Adb {
    param([string[]]$AdbArg)
    (& $adb @adbArgs @AdbArg 2>$null) | Out-String
}

# --- 1. find the device (and learn its serial, so a Wi-Fi transport can be re-created later) --
if (-not $Serial) {
    $online = @(& $adb devices 2>$null | Where-Object { $_ -match "`t(device|unauthorized)$" } | ForEach-Object { ($_ -split "`t")[0] })
    if ($online.Count -gt 0) { $Serial = $online[0]; $adbArgs = @('-s', $Serial) }
}
$state = (Adb @('get-state')).Trim()
if ($state -eq 'unauthorized') {
    "Device $Serial is 'unauthorized' -- this PC's adb key is not trusted yet."
    "Unlock the Portal screen and tap Allow on 'Allow USB debugging?' (tick 'Always allow from this computer'),"
    "then run this again. No prompt? Settings -> System -> Developer options -> USB debugging off/on,"
    "or toggle the Quick Settings 'USB Hub' tile to USB-C and use the cable."
    exit 1
}
if ($state -ne 'device') {
    "No adb device in 'device' state (got: '$state')."
    "On the Portal: Developer options -> USB debugging ON, Quick Settings -> USB Hub tile -> USB-C, accept the RSA prompt."
    "Over Wi-Fi: adb connect <PORTAL_IP>:5555   (then pass -Serial <PORTAL_IP>:5555 if needed)"
    exit 1
}
"device: $Serial"

# --- 2. adb root (the ID lives in GMS app-private storage) --------------------------------
"--- adb root (restarts adbd)"
Adb @('root') | Out-Null
# adbd restarts as root: over USB it re-enumerates by itself, but over Wi-Fi the TCP transport is
# gone for good -- so poll `get-state` (re-issuing `adb connect`) instead of `adb wait-for-device`,
# which never returns once the transport has disappeared.
$deadline = (Get-Date).AddSeconds(30)
while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 700
    if (((Adb @('get-state')).Trim()) -eq 'device') { break }
    if ($Serial -match ':') { & $adb connect $Serial 2>$null | Out-Null }
}

$id = (Adb @('shell', 'id')).Trim()
if ($id -notmatch 'uid=0') {
    "adb root did not take effect (id: $id)"
    if ($Serial -and $Serial -match ':') { "Wi-Fi adb drops when adbd restarts -> re-run 'adb connect $Serial' and run this script again." }
    exit 1
}
"    ok: $id"

# --- 3. read the decimal GSF Android ID ---------------------------------------------------
$xml = Adb @('shell', "cat $checkin")
$gsf = $null
if ($xml -match 'android_id[^>]*>\s*(\d+)') { $gsf = $Matches[1] }

if (-not $gsf) {
    "Could not read android_id from $checkin."
    "  - Open the Play Store once (or add the Google account) so GMS performs a check-in, then run this again."
    "  - Without root, an app such as 'Device ID' (Evozi) shows the same value as 'Google Services Framework ID'."
    exit 1
}

"GSF Android ID (decimal): $gsf"
try { Set-Clipboard -Value $gsf; "    copied to clipboard" } catch { "    (could not copy to clipboard: $($_.Exception.Message))" }

# --- 4. registration page ------------------------------------------------------------------
if (-not $NoBrowser) {
    if ($Apply) { "Opening $page -- paste the ID (Ctrl+V) and submit; forcing the GMS check-in next." }
    else        { "Opening $page  -- paste the ID (Ctrl+V), submit, then re-run with -Apply." }
    try { Start-Process $page } catch { "    (open it manually: $page)" }
} else {
    if ($Apply) { "Register $gsf at $page -- forcing the GMS check-in now." }
    else        { "Register $gsf at $page  then re-run with -Apply." }
}

if (-not $Apply) {
    ""
    "Next: paste the ID at $page, submit, then run:"
    "  powershell -ExecutionPolicy Bypass -File scripts\windows\register-play-protect.ps1 -Apply"
    & $adb @adbArgs unroot 2>$null | Out-Null
    exit 0
}

# --- 5. -Apply: force a GMS check-in + drop the stale compliance caches ---------------------
# (upstream Q-HEN README, "Play Protect Certification (GMS)", step 3 -- run through a pushed .sh
#  file so no PowerShell/Windows quoting ever reaches the device shell)
$sh = @'
#!/system/bin/sh
# qhen-gms-checkin.sh -- pull the fresh Play Protect verdict without waiting for noncompliant_sync.
am broadcast -a android.server.checkin.CHECKIN -p com.google.android.gms
am broadcast -a android.provider.Telephony.SECRET_CODE -d android_secret_code://2432546 -p com.google.android.gms
sleep 5
for cache_file in /data/user/0/*/cache/gmscompliance.pb; do
  [ -f "$cache_file" ] || continue
  am force-stop "$(echo "$cache_file" | cut -d/ -f5)"
  rm -f "$cache_file"
done
am force-stop com.google.android.gms
rm -f /data/user/0/com.google.android.gms/files/gmscompliance/shared/cache.pb
echo CHECKIN_DONE
'@

$shPath = Join-Path $env:TEMP 'qhen-gms-checkin.sh'
[System.IO.File]::WriteAllText($shPath, ($sh -replace "`r`n", "`n"), (New-Object System.Text.UTF8Encoding($false)))

"--- forcing a GMS check-in"
& $adb @adbArgs push $shPath /data/local/tmp/qhen-gms-checkin.sh 2>$null | Out-Null
Adb @('shell', 'sh /data/local/tmp/qhen-gms-checkin.sh')
& $adb @adbArgs shell rm -f /data/local/tmp/qhen-gms-checkin.sh 2>$null | Out-Null
& $adb @adbArgs unroot 2>$null | Out-Null

""
"Reopen the Play Store. If it still blocks you, give it a few minutes to propagate and re-run -Apply."
