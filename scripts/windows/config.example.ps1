# Copy to config.ps1 (same folder) and adjust. Every script dot-sources it when present.
# Values below are the ones this guide was verified with - change them for your machine.
$env:ADB        = 'C:\esp\android-tools\platform-tools\adb.exe'
$env:SEVENZIP   = 'C:\Program Files\7-Zip\7z.exe'
$env:WSL_DISTRO = 'Ubuntu-24.04'
$env:WSL_USER   = 'mbcrump'
$env:LAN_CIDR   = '10.0.0.0/24'
$env:QHEN_PORT  = '8080'
