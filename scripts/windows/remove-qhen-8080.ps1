#Requires -RunAsAdministrator
# Remove the two firewall rules created by allow-qhen-8080.ps1.
$cfg = Join-Path $PSScriptRoot 'config.ps1'
if (Test-Path $cfg) { . $cfg }

Remove-NetFirewallHyperVRule -Name 'Q-HEN-qhen_serve-8080' -ErrorAction SilentlyContinue
Get-NetFirewallRule -DisplayName 'Q-HEN*' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
"remaining Q-HEN rules:"
@(Get-NetFirewallHyperVRule -Name 'Q-HEN*' -ErrorAction SilentlyContinue).Count
@(Get-NetFirewallRule -DisplayName 'Q-HEN*' -ErrorAction SilentlyContinue).Count
