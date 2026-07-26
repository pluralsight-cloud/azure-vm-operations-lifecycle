#Requires -Modules Az.Network, Az.Compute
<#
  Module 3 — Az parity for 05-verify-paths.sh.
  Paired positive/negative proofs on BOTH the network plane and the identity
  plane.
#>
$ErrorActionPreference = "Stop"
$rg = "rg-globomantics-prod"; $loc = "westus2"

$nw   = Get-AzNetworkWatcher -Location $loc
$vmId = (Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-web).Id

# POSITIVE: client peer -> port 80 should be Allowed.
# RemotePort "*" is required (not 0) for Inbound checks.
Test-AzNetworkWatcherIPFlow -NetworkWatcher $nw -TargetVirtualMachineId $vmId `
  -Direction Inbound -Protocol TCP -LocalIPAddress 10.100.1.4 -LocalPort 80 `
  -RemoteIPAddress 10.100.1.10 -RemotePort "*"

# NEGATIVE: internet -> port 22 should be Denied.
Test-AzNetworkWatcherIPFlow -NetworkWatcher $nw -TargetVirtualMachineId $vmId `
  -Direction Inbound -Protocol TCP -LocalIPAddress 10.100.1.4 -LocalPort 22 `
  -RemoteIPAddress 203.0.113.10 -RemotePort "*"

# End-to-end proof from the jump peer.
$src = (Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-jump).Id
Test-AzNetworkWatcherConnectivity -NetworkWatcher $nw -SourceId $src -DestinationId $vmId -DestinationPort 80

# --- Network plane proven. Identity plane, from inside the VM over Bastion:
# Connect-AzAccount -Identity
#
# POSITIVE: the workload identity's granted read should succeed.
# Get-AzStorageBlob -Container lob-data -Context (New-AzStorageContext -StorageAccountName stglobomanticslob -UseConnectedAccount)
#
# NEGATIVE: the workload identity was never granted write — this must fail.
# "this upload should fail" | Out-File -FilePath "$env:TEMP\should-fail.txt"
# Set-AzStorageBlobContent -File "$env:TEMP\should-fail.txt" -Container lob-data -Blob should-fail.txt `
#   -Context (New-AzStorageContext -StorageAccountName stglobomanticslob -UseConnectedAccount)
