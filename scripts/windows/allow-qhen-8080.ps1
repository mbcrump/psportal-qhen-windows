#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Allow inbound TCP 8080 (qhen_serve) from the LAN into WSL - needed in WSL mirrored networking.
.DESCRIPTION
  Two layers block it by default and both must be opened:
    1. WSL's Hyper-V firewall: Get-NetFirewallHyperVVMSetting shows DefaultInboundAction = Block
       for the WSL VM creator {40E0AC32-46A5-438A-A0B2-2B479E8F2E90}.
    2. Windows Defender Firewall (implicit default inbound = Block) - the LAN IP belongs to Windows.
  Both rules are scoped to $env:LAN_CIDR so only your LAN can reach the proxy.
  NOTE: Test-NetConnection <host-ip> -Port 8080 from this PC will still be False in mirrored mode
  (host->WSL loopback relay isn't wired) - verify from the Portal instead.
#>
$cfg = Join-Path $PSScriptRoot 'config.ps1'
if (Test-Path $cfg) { . $cfg }

$port = if ($env:QHEN_PORT) { $env:QHEN_PORT } else { '8080' }
$cidr = if ($env:LAN_CIDR) { $env:LAN_CIDR } else { '10.0.0.0/24' }
$wslCreator = '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}'
$hyperVName = 'Q-HEN-qhen_serve-8080'
$winName    = "Q-HEN qhen_serve (TCP $port, LAN)"

if (-not (Get-NetFirewallHyperVRule -Name $hyperVName -ErrorAction SilentlyContinue)) {
    New-NetFirewallHyperVRule -Name $hyperVName -DisplayName $winName `
        -Direction Inbound -Protocol TCP -LocalPorts $port `
        -RemoteAddresses $cidr -Action Allow -VMCreatorId $wslCreator | Out-Null
    "added Hyper-V rule $hyperVName"
} else { "Hyper-V rule $hyperVName already present" }

if (-not (Get-NetFirewallRule -DisplayName $winName -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -DisplayName $winName -Direction Inbound -Protocol TCP `
        -LocalPort $port -RemoteAddress $cidr -Profile Private -Action Allow | Out-Null
    "added Windows Firewall rule '$winName'"
} else { "Windows Firewall rule '$winName' already present" }

"--- Hyper-V firewall rules:"
Get-NetFirewallHyperVRule -Name 'Q-HEN*' |
    Format-List Name, DisplayName, Direction, LocalPorts, RemoteAddresses, Action, Enabled
"--- Windows Firewall rules:"
Get-NetFirewallRule -DisplayName 'Q-HEN*' |
    Format-List DisplayName, Direction, Action, Enabled, Profile
