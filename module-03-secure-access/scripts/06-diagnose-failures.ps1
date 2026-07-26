#Requires -Modules Az.Network, Az.Compute, Az.Resources
<#
  Module 3 — Az parity for 06-diagnose-failures.sh.
  Pre-staged (see 00-prereqs.ps1): vm-globomantics-partner, a real VM in the
  same VNet/subnet but excluded from every ASG.
#>
$ErrorActionPreference = "Stop"
$rg = "rg-globomantics-prod"; $loc = "westus2"

# --- PRE-STAGING (run once, first, AFTER 04-workload-identity.ps1 has
# granted the correct Storage Blob Data Reader assignment) ---
# Moves that grant off stglobomanticslob and onto stglobomantics-wrong, which
# is the authorization failure this step diagnoses. Uncomment to (re)stage it.
# $objId       = (Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-web).Identity.PrincipalId
# $correctSaId = (Get-AzStorageAccount -ResourceGroupName $rg -Name stglobomanticslob).Id
# $wrongSaId   = (Get-AzStorageAccount -ResourceGroupName $rg -Name stglobomantics-wrong).Id
# Get-AzRoleAssignment -ObjectId $objId -Scope $correctSaId -RoleDefinitionName "Storage Blob Data Reader" |
#   Remove-AzRoleAssignment
# New-AzRoleAssignment -ObjectId $objId -RoleDefinitionName "Storage Blob Data Reader" -Scope $wrongSaId | Out-Null

$nw        = Get-AzNetworkWatcher -Location $loc
$vmId      = (Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-web).Id
$partnerVm = Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-partner
$partnerIp = (Get-AzNetworkInterface -ResourceId $partnerVm.NetworkProfile.NetworkInterfaces[0].Id).IpConfigurations[0].PrivateIpAddress

# Failure 1 — network: vm-globomantics-partner has a real route but isn't in
# any ASG, so no allow rule covers it.
# RemotePort "*" is required (not 0) for Inbound checks.
Test-AzNetworkWatcherIPFlow -NetworkWatcher $nw -TargetVirtualMachineId $vmId `
  -Direction Inbound -Protocol TCP -LocalIPAddress 10.100.1.4 -LocalPort 80 `
  -RemoteIPAddress $partnerIp -RemotePort "*"

# Next hop runs FROM the unauthorized source TOWARD the web VM — confirms the
# route exists, so the deny above is a security-rule decision, not a routing
# gap.
Get-AzNetworkWatcherNextHop -NetworkWatcher $nw -TargetVirtualMachineId $partnerVm.Id `
  -SourceIPAddress $partnerIp -DestinationIPAddress 10.100.1.4

# Failure 2 — identity: IMDS token from inside the VM (proxy bypassed).
$script = "curl -s -o /dev/null -w 'HTTP %{http_code}\n' -H Metadata:true --noproxy '*' 'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://storage.azure.com/'"
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName vm-globomantics-web -CommandId RunShellScript -ScriptString $script

# The token call succeeds (proves authentication only). From inside the VM
# (via Bastion, same session as step 4/5), attempting the actual operation
# fails with a Storage-side 403 — the request reached Storage, so this is an
# authorization problem, not a network or authentication one:
# Connect-AzAccount -Identity
# Get-AzStorageBlob -Container lob-data -Context (New-AzStorageContext -StorageAccountName stglobomanticslob -UseConnectedAccount)
#
# Check the role at the storage account we expect first, rather than
# scrolling every assignment on the identity.
$objId = (Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-web).Identity.PrincipalId
$saId  = (Get-AzStorageAccount -ResourceGroupName $rg -Name stglobomanticslob).Id
Get-AzRoleAssignment -ObjectId $objId -Scope $saId | Format-Table RoleDefinitionName, Scope
# Comes back empty at that scope — widen the search:
Get-AzRoleAssignment -ObjectId $objId | Format-Table RoleDefinitionName, Scope
