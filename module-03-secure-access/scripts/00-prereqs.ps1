#Requires -Modules Az.Storage, Az.OperationalInsights, Az.KeyVault, Az.Resources, Az.Compute, Az.Network
<#
  Module 3, step 0 — Az parity for 00-prereqs.sh. Includes an unauthorized
  test peer VM (vm-globomantics-partner) used in step 6.
#>
$ErrorActionPreference = "Stop"
$rg = "rg-globomantics-prod"; $loc = "westus2"

Register-AzResourceProvider -ProviderNamespace Microsoft.Insights | Out-Null
Register-AzResourceProvider -ProviderNamespace Microsoft.OperationalInsights | Out-Null
Register-AzResourceProvider -ProviderNamespace Microsoft.KeyVault | Out-Null

New-AzStorageAccount -ResourceGroupName $rg -Name stglobomanticsflow -Location $loc -SkuName Standard_LRS -Kind StorageV2 -MinimumTlsVersion TLS1_2 -PublicNetworkAccess Enabled | Out-Null
New-AzOperationalInsightsWorkspace -ResourceGroupName $rg -Name law-globomantics -Location $loc | Out-Null

$lob = New-AzStorageAccount -ResourceGroupName $rg -Name stglobomanticslob -Location $loc -SkuName Standard_LRS -Kind StorageV2 -MinimumTlsVersion TLS1_2 -PublicNetworkAccess Enabled
# On subs where shared-key auth is disabled by policy, use Entra auth
# (-UseConnectedAccount). Even an Owner needs a DATA-plane role to write blobs.
$me = (Get-AzADUser -SignedIn).Id
New-AzRoleAssignment -ObjectId $me -RoleDefinitionName "Storage Blob Data Contributor" -Scope $lob.Id | Out-Null
Start-Sleep -Seconds 60
$ctx = New-AzStorageContext -StorageAccountName stglobomanticslob -UseConnectedAccount
New-AzStorageContainer -Name lob-data -Context $ctx | Out-Null
"sample lob record" | Out-File -FilePath "$env:TEMP\lob-sample.txt"
Set-AzStorageBlobContent -File "$env:TEMP\lob-sample.txt" -Container lob-data -Blob lob-sample.txt -Context $ctx -Force | Out-Null

# CRITICAL: -EnableRbacAuthorization is what makes the workload-identity step's
# RBAC role effective. -PublicNetworkAccess Enabled keeps the workload-identity secret read
# reachable over the public path (some subs/policies default vaults to disabled,
# which yields a ForbiddenByConnection on read).
$kv = New-AzKeyVault -ResourceGroupName $rg -VaultName kv-globomantics-lob -Location $loc -EnableRbacAuthorization -PublicNetworkAccess Enabled
$me = (Get-AzADUser -SignedIn).Id
New-AzRoleAssignment -ObjectId $me -RoleDefinitionName "Key Vault Secrets Officer" -Scope $kv.ResourceId | Out-Null
Start-Sleep -Seconds 60
Set-AzKeyVaultSecret -VaultName kv-globomantics-lob -Name lob-api-key -SecretValue (ConvertTo-SecureString "REDACTED-demo-key" -AsPlainText -Force) | Out-Null

# --- The jump VM is inherited from Module 2 — verify it exists. Its ASG
#     (asg-globomantics-clients) and NIC membership are created first in
#     step 2 (02-restrict-network), so they are intentionally NOT staged here. ---
if (-not (Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-jump -ErrorAction SilentlyContinue)) { throw "MISSING: vm-globomantics-jump (expected client peer from Module 2)" }
Set-AzVMExtension -ResourceGroupName $rg -VMName vm-globomantics-jump -Name NetworkWatcherAgentLinux `
  -Publisher Microsoft.Azure.NetworkWatcher -ExtensionType NetworkWatcherAgentLinux -TypeHandlerVersion 1.4 | Out-Null

# --- Step 6 prerequisite: an unauthorized-but-routable test source ---
# Same VNet/subnet as the web VM, so a real route exists — but deliberately
# not added to any ASG, so no NSG allow rule covers it.
New-AzVM -ResourceGroupName $rg -Name vm-globomantics-partner -Location $loc `
  -Image Ubuntu2404 -Size Standard_B1s `
  -VirtualNetworkName vnet-globomantics-prod -SubnetName snet-web `
  -OpenPorts @() | Out-Null

# --- Step 6 prerequisite: the wrong-scope target for the misconfiguration ---
# An otherwise-unused storage account. Step 6's README/pre-staging block moves
# the Blob Data Reader grant here (after step 4 creates it) so there's a real
# authorization failure to diagnose.
New-AzStorageAccount -ResourceGroupName $rg -Name stglobomantics-wrong -Location $loc -SkuName Standard_LRS -Kind StorageV2 -MinimumTlsVersion TLS1_2 | Out-Null
