#Requires -Modules Az.Accounts, Az.Compute, Az.Network
<#
  Module 2 — confirm health and reachability.
  Azure PowerShell (Az) parity for 02-confirm-health.sh.
#>
$ErrorActionPreference = 'Stop'
$rg   = 'rg-globomantics-prod'
$vm   = 'vm-globomantics-web'
$jump = 'vm-globomantics-jump'

# 1) Power + provisioning state.
(Get-AzVM -ResourceGroupName $rg -Name $vm -Status).Statuses |
  Select-Object Code, DisplayStatus

# 2) Resource Health via ARM (no first-party Get-* cmdlet; use Invoke-AzRestMethod).
$vmId = (Get-AzVM -ResourceGroupName $rg -Name $vm).Id
$path = "$vmId/providers/Microsoft.ResourceHealth/availabilityStatuses/current?api-version=2024-02-01"
(Invoke-AzRestMethod -Method GET -Path $path).Content |
  ConvertFrom-Json | Select-Object -ExpandProperty properties |
  Select-Object availabilityState

# 3) Reachability from the jump peer.
$nw    = Get-AzNetworkWatcher | Where-Object { $_.Location -eq (Get-AzResourceGroup $rg).Location } | Select-Object -First 1
$srcId = (Get-AzVM -ResourceGroupName $rg -Name $jump).Id
$dstId = $vmId
# Filtered to ConnectionStatus; returns Unreachable in this module (DenyWebInbound).
Test-AzNetworkWatcherConnectivity -NetworkWatcher $nw -SourceId $srcId -DestinationId $dstId `
  -Protocol Tcp -DestinationPort 80 | Select-Object ConnectionStatus
